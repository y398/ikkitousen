# ==================================================
# ファイル名: HelpDialog.gd
# 概要: 全画面共通の操作ヘルプおよび全カード一覧（図鑑）を表示するモーダルダイアログクラスである
# ==================================================

extends CanvasLayer

const CardDatabase = preload("res://scripts/core/CardDatabase.gd")

signal closed

var context_mode: String = "game"
var current_tab: String = "rules" # rules / cards
var current_filter: String = "all" # all / 兵 / 壁 / 罠 / 成

var rules_tab_button: Button
var cards_tab_button: Button
var rules_container: Control
var cards_container: Control
var filter_buttons: Dictionary = {}
var cards_list_vbox: VBoxContainer
var cards_scroll: ScrollContainer
var texture_cache: Dictionary = {}

# 移動種別ごとの分かりやすい説明文テーブル
const MOVEMENT_DESCRIPTIONS: Dictionary = {
	"pawn": "前1マスへ移動",
	"lance": "前方へ何マスでも直進",
	"knight": "2マス前・左右1マスへ跳躍（駒や竹束を飛び越える）",
	"silver": "前3方向と斜め後ろ2方向へ1マス移動",
	"gold": "縦横と斜め前2方向へ1マス移動",
	"bishop": "斜め4方向へ何マスでも直進",
	"rook": "縦横4方向へ何マスでも直進",
	"horse": "斜め何マスでも移動＋縦横1マス移動",
	"dragon": "縦横何マスでも移動＋斜め1マス移動",
	"hatamoto": "前1マスまたは後ろ1マスへ移動",
	"archer": "斜め前2方向へ1マス移動（後退不可）",
	"promoted_archer": "周囲8方向すべてに1マス移動"
}


# ダイアログを生成して指定ノードに追加する静的ヘルパー
static func show_dialog(parent: Node, mode: String = "game", initial_tab: String = "rules") -> CanvasLayer:
	var script_res: Script = load("res://scripts/scenes/HelpDialog.gd")
	var dialog: CanvasLayer = script_res.new()
	dialog.context_mode = mode
	dialog.current_tab = initial_tab
	parent.add_child(dialog)
	return dialog


func _ready() -> void:
	layer = 180
	_build_ui()
	_switch_tab(current_tab)


func _build_ui() -> void:
	# 背景の暗転（クリックで閉じる）
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.84)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			close()
	)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 540)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.105, 0.165, 0.98)
	panel_style.border_color = Color(0.45, 0.65, 0.95)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	# ヘッダー行（タイトル＋タブ切替＋閉じるボタン）
	var header_hbox := HBoxContainer.new()
	header_hbox.add_theme_constant_override("separation", 10)
	vbox.add_child(header_hbox)

	var title_lbl := Label.new()
	title_lbl.text = "一騎当千 ヘルプ＆カード図鑑"
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", Color(0.45, 0.85, 1.0))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header_hbox.add_child(title_lbl)

	rules_tab_button = Button.new()
	rules_tab_button.text = "操作・ルール"
	rules_tab_button.custom_minimum_size = Vector2(120, 34)
	rules_tab_button.focus_mode = Control.FOCUS_NONE
	rules_tab_button.add_theme_font_size_override("font_size", 13)
	rules_tab_button.pressed.connect(func(): _switch_tab("rules"))
	header_hbox.add_child(rules_tab_button)

	cards_tab_button = Button.new()
	cards_tab_button.text = "カード一覧"
	cards_tab_button.custom_minimum_size = Vector2(120, 34)
	cards_tab_button.focus_mode = Control.FOCUS_NONE
	cards_tab_button.add_theme_font_size_override("font_size", 13)
	cards_tab_button.pressed.connect(func(): _switch_tab("cards"))
	header_hbox.add_child(cards_tab_button)

	var close_btn := Button.new()
	close_btn.text = "閉じる (Esc)"
	close_btn.custom_minimum_size = Vector2(100, 34)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.add_theme_font_size_override("font_size", 13)
	_apply_button_style(close_btn, Color(0.14, 0.16, 0.23), Color(0.45, 0.52, 0.65), Color(0.75, 0.85, 1.0))
	close_btn.pressed.connect(close)
	header_hbox.add_child(close_btn)

	var sep := HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.25, 0.30, 0.42))
	vbox.add_child(sep)

	# コンテンツ領域（タブ1: 操作・ルール、タブ2: カード一覧）
	_build_rules_tab(vbox)
	_build_cards_tab(vbox)


# 操作・ルールタブを構築する
func _build_rules_tab(parent: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	rules_container = scroll

	var help_text := Label.new()
	help_text.text = _get_rules_text_for_context()
	help_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	help_text.custom_minimum_size.x = 640.0
	help_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_text.add_theme_font_size_override("font_size", 13)
	help_text.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98))
	scroll.add_child(help_text)


# 画面文脈に合わせた操作・ルール解説文を返す
func _get_rules_text_for_context() -> String:
	var deck_section := """【デッキ構築のルール】
・メインデッキ：ちょうど20枚、デッキコスト合計20以内（兵・壁・罠から編成）
・成デッキ：ちょうど5枚（成カードから編成）
・同名カード上限：各カードに設定された最大枚数まで（基本2枚、歩など一部例外あり）

【デッキ構築の操作方法】
・カードの追加：左下の所持カード一覧からクリック、または右側のデッキ枠へドラッグ＆ドロップ
・カードの削除：右側のデッキ内のカードをクリック、または左側の一覧へドラッグ＆ドロップ
・編集モード切替：「メインデッキ編集」「成デッキ編集」ボタンで表示一覧を切り替え"""

	var game_section := """【対戦中の基本操作】
・カード選択／召喚：手札をクリックして選択後、盤面の薄緑マスをクリック
・駒の移動：自分の駒をクリックして選択後、移動可能マスをクリック
・手番終了：画面右下の「手番終了」ボタン または [Space] キー
・選択解除：画面右下の「選択解除」ボタン または [Esc] キー
・文脈アクション：弓手・成弓選択時の攻撃 [A] キー、特殊罠（伏兵・石落とし）選択時の手動起動 [F] キー
・成デッキ／対局ログ：右下の「成デッキ確認」ボタン、または対局ログパネルをクリックして全履歴を確認"""

	var common_rules := """【勝利条件とターンの流れ】
・勝利条件：相手の「王」を捕獲するか、遠隔攻撃・罠等で討ち取ると勝利となります
・コスト回復：毎ターン基本 +2 コスト回復します（盤面の領地「2五」「8五」を占領すると回復量が増加）
・備蓄システム：手番終了時に余ったコストは最大 3 まで「備蓄」に貯まり、次ターン以降の召喚や起動に使えます

【駒の捕獲とスリーブ（裏面）】
・相手の駒を捕獲すると自分の手札に加わり、自分の駒として再利用できます（成駒を捕獲した場合は元の駒に戻る）
・相手の手札裏面は元々の所有陣営のスリーブ色（先手:紺／後手:赤）で表示されるため、奪われた自陣の駒が相手手札にあるか見分けられます

【カードの種類と成り】
・兵：盤面に召喚して移動・攻撃する駒（敵陣1〜3段への進入等で対応する成カードへ昇格可能）
・成：成デッキに編成しておく強化駒（ゲーム中は盤面上で昇格して登場する）
・壁：進路を塞ぐ障害物（コストを支払って破壊可能）
・罠：裏向きで盤面に伏せ、敵が進入・通過した際の自動発動や、自ターンでの手動起動が可能"""

	if context_mode == "deck":
		return deck_section + "\n\n" + common_rules + "\n\n" + game_section
	if context_mode == "game":
		return game_section + "\n\n" + common_rules + "\n\n" + deck_section
	return common_rules + "\n\n" + game_section + "\n\n" + deck_section


# カード一覧（図鑑）タブを構築する
func _build_cards_tab(parent: VBoxContainer) -> void:
	var container := VBoxContainer.new()
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.add_theme_constant_override("separation", 8)
	parent.add_child(container)
	cards_container = container

	# カテゴリフィルタボタン行
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 6)
	container.add_child(filter_row)

	var all_count := CardDatabase.get_card_names_for_categories(["兵", "壁", "罠", "成"]).size()
	var filter_defs := [
		{"key": "all", "label": "すべて (%d)" % all_count},
		{"key": "兵", "label": "兵 (%d)" % CardDatabase.get_card_names_for_categories(["兵"]).size()},
		{"key": "壁", "label": "壁 (%d)" % CardDatabase.get_card_names_for_categories(["壁"]).size()},
		{"key": "罠", "label": "罠 (%d)" % CardDatabase.get_card_names_for_categories(["罠"]).size()},
		{"key": "成", "label": "成 (%d)" % CardDatabase.get_card_names_for_categories(["成"]).size()}
	]

	for f_def in filter_defs:
		var f_key: String = str(f_def["key"])
		var btn := Button.new()
		btn.text = str(f_def["label"])
		btn.custom_minimum_size = Vector2(96, 30)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): _apply_card_filter(f_key))
		filter_row.add_child(btn)
		filter_buttons[f_key] = btn

	cards_scroll = ScrollContainer.new()
	cards_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	container.add_child(cards_scroll)

	cards_list_vbox = VBoxContainer.new()
	cards_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_list_vbox.add_theme_constant_override("separation", 8)
	cards_scroll.add_child(cards_list_vbox)

	_apply_card_filter("all")


# タブの表示切り替えを行う
func _switch_tab(tab_name: String) -> void:
	current_tab = tab_name
	var is_rules := (tab_name == "rules")

	if is_instance_valid(rules_container):
		rules_container.visible = is_rules
	if is_instance_valid(cards_container):
		cards_container.visible = not is_rules

	_update_tab_button_visuals()


func _update_tab_button_visuals() -> void:
	var is_rules := (current_tab == "rules")
	if is_instance_valid(rules_tab_button):
		if is_rules:
			_apply_button_style(rules_tab_button, Color(0.16, 0.25, 0.40), Color(0.45, 0.78, 1.0), Color(0.65, 0.90, 1.0), 2)
		else:
			_apply_button_style(rules_tab_button, Color(0.11, 0.13, 0.19), Color(0.32, 0.38, 0.48), Color(0.55, 0.65, 0.80), 1)
	if is_instance_valid(cards_tab_button):
		if not is_rules:
			_apply_button_style(cards_tab_button, Color(0.16, 0.25, 0.40), Color(0.85, 0.70, 0.35), Color(1.0, 0.85, 0.45), 2)
		else:
			_apply_button_style(cards_tab_button, Color(0.11, 0.13, 0.19), Color(0.32, 0.38, 0.48), Color(0.55, 0.65, 0.80), 1)


# 指定カテゴリでカード一覧を再構築する
func _apply_card_filter(filter_key: String) -> void:
	current_filter = filter_key

	for key in filter_buttons.keys():
		var btn: Button = filter_buttons[key]
		if str(key) == filter_key:
			_apply_button_style(btn, Color(0.18, 0.24, 0.36), Color(0.85, 0.70, 0.35), Color(1.0, 0.85, 0.45), 2)
		else:
			_apply_button_style(btn, Color(0.10, 0.12, 0.18), Color(0.28, 0.34, 0.44), Color(0.55, 0.65, 0.80), 1)

	if cards_list_vbox == null:
		return

	for child in cards_list_vbox.get_children():
		cards_list_vbox.remove_child(child)
		child.queue_free()

	var categories := ["兵", "壁", "罠", "成"] if filter_key == "all" else [filter_key]
	var card_names: Array[String] = CardDatabase.get_card_names_for_categories(categories)

	for card_name in card_names:
		var card: Dictionary = CardDatabase.get_card(card_name)
		if card.is_empty():
			continue
		cards_list_vbox.add_child(_create_card_entry_panel(card_name, card))

	if is_instance_valid(cards_scroll):
		cards_scroll.scroll_vertical = 0


# 1枚分のカード詳細パネルを生成する
func _create_card_entry_panel(card_name: String, card: Dictionary) -> Control:
	var row_panel := PanelContainer.new()
	row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var category := str(card.get("category", ""))
	var cat_color := _category_color(category)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.125, 0.19)
	style.border_color = Color(cat_color.r, cat_color.g, cat_color.b, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	row_panel.add_theme_stylebox_override("panel", style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	row_panel.add_child(hbox)

	# 左側: サムネイル画像またはフォールバック表示
	var tex: Texture2D = _get_card_texture(card_name)
	if tex != null:
		var pic := TextureRect.new()
		pic.texture = tex
		pic.custom_minimum_size = Vector2(54, 76)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		hbox.add_child(pic)
	else:
		var fallback := PanelContainer.new()
		fallback.custom_minimum_size = Vector2(54, 76)
		var fb_style := StyleBoxFlat.new()
		fb_style.bg_color = Color(0.90, 0.86, 0.76)
		fb_style.border_color = cat_color
		fb_style.set_border_width_all(2)
		fb_style.set_corner_radius_all(4)
		fallback.add_theme_stylebox_override("panel", fb_style)
		var fb_lbl := Label.new()
		fb_lbl.text = card_name
		fb_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fb_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fb_lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		fb_lbl.add_theme_font_size_override("font_size", 14 if card_name.length() <= 2 else 11)
		fb_lbl.add_theme_color_override("font_color", Color(0.10, 0.12, 0.18))
		fallback.add_child(fb_lbl)
		hbox.add_child(fallback)

	# 右側: 名前・ステータス・効果説明
	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 4)
	hbox.add_child(info_vbox)

	var top_line := HBoxContainer.new()
	top_line.add_theme_constant_override("separation", 8)
	info_vbox.add_child(top_line)

	# 種別バッジ
	var badge_panel := PanelContainer.new()
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = cat_color
	badge_style.set_corner_radius_all(4)
	badge_style.content_margin_left = 7
	badge_style.content_margin_right = 7
	badge_style.content_margin_top = 2
	badge_style.content_margin_bottom = 2
	badge_panel.add_theme_stylebox_override("panel", badge_style)
	var badge_lbl := Label.new()
	badge_lbl.text = category
	badge_lbl.add_theme_font_size_override("font_size", 11)
	badge_lbl.add_theme_color_override("font_color", Color.WHITE)
	badge_panel.add_child(badge_lbl)
	top_line.add_child(badge_panel)

	# カード名
	var name_lbl := Label.new()
	name_lbl.text = card_name
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	top_line.add_child(name_lbl)

	# コスト＆上限情報
	var stats_parts := PackedStringArray()
	if category == "成":
		var base_name := str(card.get("promotes_from", ""))
		if not base_name.is_empty():
			stats_parts.append("成り元：%s" % base_name)
		stats_parts.append("成デッキ編成枠")
	else:
		stats_parts.append("召喚コスト %d" % int(card.get("cost", 0)))
		stats_parts.append("デッキコスト %d" % int(card.get("deckcost", 0)))
	var max_copies := int(card.get("max_copies", 2))
	stats_parts.append("上限 %s" % ("無制限" if max_copies < 0 else "%d枚" % max_copies))

	var stats_lbl := Label.new()
	stats_lbl.text = "  |  ".join(stats_parts)
	stats_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stats_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stats_lbl.add_theme_font_size_override("font_size", 12)
	stats_lbl.add_theme_color_override("font_color", Color(0.85, 0.78, 0.48))
	top_line.add_child(stats_lbl)

	# 詳細説明文
	var desc_lbl := Label.new()
	desc_lbl.text = _build_card_description(card_name, card)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	desc_lbl.custom_minimum_size.x = 520.0
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_lbl.add_theme_font_size_override("font_size", 12)
	desc_lbl.add_theme_color_override("font_color", Color(0.84, 0.88, 0.95))
	info_vbox.add_child(desc_lbl)

	return row_panel


# カード種別に応じた色を取得する
func _category_color(category: String) -> Color:
	match category:
		"兵":
			return Color(0.22, 0.45, 0.80)
		"壁":
			return Color(0.55, 0.36, 0.20)
		"罠":
			return Color(0.70, 0.22, 0.24)
		"成":
			return Color(0.76, 0.56, 0.16)
		_:
			return Color(0.35, 0.40, 0.50)


# カードデータから移動・壁・罠・固有効果の分かりやすい説明文を組み立てる
func _build_card_description(_card_name: String, card: Dictionary) -> String:
	var lines := PackedStringArray()
	var category := str(card.get("category", ""))
	var move_type := str(card.get("movement_type", "none"))

	# 移動パターンの説明
	if MOVEMENT_DESCRIPTIONS.has(move_type):
		lines.append("【移動】" + str(MOVEMENT_DESCRIPTIONS[move_type]))

	# 壁の効果
	if category == "壁":
		var wall_len := int(card.get("wall_length", 1))
		var destroy_cost := int(card.get("destroy_cost", 0))
		var blocks_knight := bool(card.get("blocks_knight", false))
		var len_text := "連続する2マスに配置" if wall_len >= 2 else "1マスに配置"
		var knight_text := "桂馬の跳躍も遮断" if blocks_knight else "桂馬の跳躍は遮断しない"
		lines.append("【壁特性】%s（破壊コスト：%d／%s）" % [len_text, destroy_cost, knight_text])

	# 罠の効果
	if category == "罠":
		var act_cost := int(card.get("activation_cost", 0))
		var trap_eff := str(card.get("trap_effect", ""))
		if trap_eff == "destroy_soldier":
			lines.append("【自動発動】敵駒（兵・王・成）がこのマスに進入・通過すると自動発動し、その敵駒を墓地へ送る")
		elif trap_eff == "ambush_three_squares":
			lines.append("【発動条件】起動コスト %d（敵兵の進入で自動発動／自ターンに手動起動も可能）：伏兵から左前・右前・後ろの敵駒1体を墓地へ送る" % act_cost)
		elif trap_eff == "stone_drop_front_two":
			lines.append("【発動条件】起動コスト %d（敵兵の進入で自動発動／自ターンに手動起動も可能）：前方1〜2マスで壁を挟まない最も手前の敵駒1体を墓地へ送る" % act_cost)

	# 固有効果テキスト（兵・成の未補完部分や召喚時効果等）
	var effect_text := str(card.get("effect_text", "")).strip_edges()
	if not effect_text.is_empty():
		# 罠と重複しない効果（弓手の遠隔攻撃や旗本の召喚時効果など）を明記する
		if category != "罠":
			if int(card.get("attack_cost", 0)) > 0:
				lines.append("【遠隔攻撃】攻撃コスト %d：正面2マス先の敵駒を討ち取る（1マス飛ばし）" % int(card.get("attack_cost", 0)))
			else:
				lines.append("【効果】" + effect_text)

	# 成り先情報
	var promo_cards: Array = card.get("promotion_cards", [])
	if not promo_cards.is_empty():
		var promo_names := PackedStringArray()
		for p in promo_cards:
			promo_names.append(str(p))
		lines.append("【成り先】" + " / ".join(promo_names))

	if lines.is_empty():
		return "効果・移動情報なし"
	return "\n".join(lines)


func _get_card_texture(card_name: String) -> Texture2D:
	if texture_cache.has(card_name):
		var cached = texture_cache[card_name]
		if cached is Texture2D:
			return cached
		return null

	var path: String = CardDatabase.get_card_image_path(card_name)
	if path.is_empty() or not ResourceLoader.exists(path):
		texture_cache[card_name] = null
		return null

	var res := load(path)
	if res is Texture2D:
		var tex := res as Texture2D
		texture_cache[card_name] = tex
		return tex

	texture_cache[card_name] = null
	return null


func _apply_button_style(btn: Button, bg: Color, border: Color, hover_border: Color, border_width: int = 1) -> void:
	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = bg
	normal_style.border_color = border
	normal_style.set_border_width_all(border_width)
	normal_style.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("normal", normal_style)

	var hover_style := StyleBoxFlat.new()
	hover_style.bg_color = bg.lightened(0.10)
	hover_style.border_color = hover_border
	hover_style.set_border_width_all(2)
	hover_style.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("hover", hover_style)


func close() -> void:
	closed.emit()
	queue_free()
