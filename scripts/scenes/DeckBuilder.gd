# ==================================================
# ファイル名: DeckBuilder.gd
# 概要: デッキ構築画面のUI制御、カードプールのドラッグ＆ドロップ、バリデーション表示およびデッキ保存・読み込みを行うシーンスクリプトである
# ==================================================

extends Control

const CardDatabase = preload("res://scripts/core/CardDatabase.gd")
const DeckRules = preload("res://scripts/core/DeckRules.gd")
const DeckLibrary = preload("res://scripts/core/DeckLibrary.gd")
const CardTileScript = preload("res://scripts/scenes/DeckCardTile.gd")
const DropZoneScript = preload("res://scripts/scenes/DeckDropZone.gd")

const DECK_SAVE_PATH := "user://deck_save.json"
const TITLE_SCENE_PATH := "res://scenes/TitleScreen.tscn"

# 右側は常に 5×4 のメインデッキと 5×1 の成デッキを1画面に収めて表示する
# カード画像の縦横比（約0.715）に合わせたサイズ
const POOL_TILE_SIZE := Vector2(88.0, 123.0)
const DECK_TILE_SIZE := Vector2(62.0, 87.0)
const GRID_GAP := 4

var main_deck: Array[String] = []
var promotion_deck: Array[String] = []
var profiles: Dictionary = {}
var active_profile_id: String = "deck_1"
var deck_name_edit: LineEdit
var editing_mode: String = "main" # main / promotion
var has_unsaved_changes: bool = false

var profile_selector: OptionButton
var main_mode_button: Button
var promotion_mode_button: Button
var save_button: Button
var available_title: Label
var active_available_list: HFlowContainer
var pool_drop_zone: Control

var main_deck_drop_zone: Control
var main_deck_list: GridContainer
var main_summary_label: Label
var main_title_label: Label
var main_switch_button: Button

var promotion_deck_drop_zone: Control
var promotion_deck_list: GridContainer
var promotion_summary_label: Label
var promotion_title_label: Label
var promotion_switch_button: Button

var validation_label: Label
var save_status_label: Label
var card_texture_cache: Dictionary = {}

# ダイアログレイヤー
var help_dialog_layer: CanvasLayer
var unsaved_dialog_layer: CanvasLayer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var loaded_library: Dictionary = DeckLibrary.load_library()
	profiles = loaded_library.get("decks", DeckLibrary.default_decks())
	active_profile_id = str(loaded_library.get("last_selected_deck_id", "deck_1"))
	if not profiles.has(active_profile_id):
		active_profile_id = DeckLibrary.ordered_deck_ids(profiles)[0]
	_build_interface()
	_refresh_profile_selector()
	_load_profile_into_editor()
	_refresh_all()
	_set_unsaved_state(false)
	var message := str(loaded_library.get("message", "デッキ一覧を読み込みました。"))
	if bool(loaded_library.get("using_defaults", false)):
		save_status_label.text = message + " デッキを編集し、保存してください。"
	else:
		save_status_label.text = message


func _build_interface() -> void:
	var background := ColorRect.new()
	background.color = Color(0.075, 0.09, 0.14)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	# 上部アクセントライン（他画面とデザインを統一）
	var top_accent := ColorRect.new()
	top_accent.color = Color(0.84, 0.65, 0.30)
	top_accent.anchor_left = 0.0
	top_accent.anchor_right = 1.0
	top_accent.offset_bottom = 4.0
	top_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_accent)

	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override("margin_left", 14)
	outer_margin.add_theme_constant_override("margin_top", 10)
	outer_margin.add_theme_constant_override("margin_right", 14)
	outer_margin.add_theme_constant_override("margin_bottom", 10)
	add_child(outer_margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 8)
	outer_margin.add_child(root_vbox)

	_build_top_bar(root_vbox)

	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	root_vbox.add_child(columns)

	_build_left_panel(columns)
	_build_right_panel(columns)


# 画面上部の共通ナビゲーション＆操作ヘッダーを構築する
func _build_top_bar(parent: VBoxContainer) -> void:
	var top_bar := HBoxContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 40)
	top_bar.add_theme_constant_override("separation", 12)
	parent.add_child(top_bar)

	# 1. タイトルへ戻るボタン（左上に統一配置）
	var title_button := Button.new()
	title_button.text = "← タイトルへ戻る"
	title_button.tooltip_text = "タイトル画面に戻る"
	title_button.custom_minimum_size = Vector2(150, 38)
	title_button.focus_mode = Control.FOCUS_NONE
	title_button.add_theme_font_size_override("font_size", 14)
	_apply_button_style(title_button, Color(0.10, 0.13, 0.19), Color(0.45, 0.52, 0.65), Color(0.75, 0.82, 0.95))
	title_button.pressed.connect(_on_back_to_title_pressed)
	top_bar.add_child(title_button)

	# 2. シーンタイトル
	var title := Label.new()
	title.text = "デッキ構築"
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	top_bar.add_child(title)

	# 3. ステータス通知ラベル
	save_status_label = Label.new()
	save_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	save_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	save_status_label.add_theme_font_size_override("font_size", 12)
	save_status_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.88))
	top_bar.add_child(save_status_label)

	# 4. 保存デッキを再読込ボタン
	var load_button := Button.new()
	load_button.text = "再読込"
	load_button.tooltip_text = "保存済みのデッキデータを再読込して未保存の変更を破棄する"
	load_button.custom_minimum_size = Vector2(90, 38)
	load_button.focus_mode = Control.FOCUS_NONE
	load_button.add_theme_font_size_override("font_size", 13)
	_apply_button_style(load_button, Color(0.11, 0.14, 0.21), Color(0.35, 0.42, 0.54), Color(0.65, 0.75, 0.90))
	load_button.pressed.connect(_load_decks)
	top_bar.add_child(load_button)

	# 5. 全デッキを保存ボタン（強調スタイル）
	save_button = Button.new()
	save_button.text = "全デッキを保存"
	save_button.tooltip_text = "編集中の内容を含め全デッキをファイルに保存する"
	save_button.custom_minimum_size = Vector2(150, 38)
	save_button.focus_mode = Control.FOCUS_NONE
	save_button.add_theme_font_size_override("font_size", 14)
	_apply_button_style(save_button, Color(0.14, 0.20, 0.30), Color(0.84, 0.65, 0.30), Color(1.0, 0.82, 0.45), 2)
	save_button.pressed.connect(_save_decks)
	top_bar.add_child(save_button)

	# 6. 操作ヘルプ「？」丸型ボタン（全画面統一配置）
	var help_button := Button.new()
	help_button.text = "?"
	help_button.tooltip_text = "デッキ構築ルール・操作ヘルプを確認する"
	help_button.custom_minimum_size = Vector2(38, 38)
	help_button.focus_mode = Control.FOCUS_NONE
	help_button.add_theme_font_size_override("font_size", 18)

	var help_style := StyleBoxFlat.new()
	help_style.bg_color = Color(0.12, 0.16, 0.24)
	help_style.border_color = Color(0.75, 0.65, 0.35)
	help_style.set_border_width_all(2)
	help_style.set_corner_radius_all(19)
	help_button.add_theme_stylebox_override("normal", help_style)

	var help_hover := StyleBoxFlat.new()
	help_hover.bg_color = Color(0.19, 0.25, 0.38)
	help_hover.border_color = Color(1.0, 0.88, 0.45)
	help_hover.set_border_width_all(2)
	help_hover.set_corner_radius_all(19)
	help_button.add_theme_stylebox_override("hover", help_hover)

	help_button.pressed.connect(_show_help_dialog)
	top_bar.add_child(help_button)


func _build_left_panel(parent: HBoxContainer) -> void:
	var left_panel := VBoxContainer.new()
	left_panel.custom_minimum_size = Vector2(380, 0)
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 1.0
	left_panel.add_theme_constant_override("separation", 8)
	parent.add_child(left_panel)

	# デッキ設定・モード切替・検証表示をコンパクトなカードパネルにまとめる
	var control_panel := PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.09, 0.115, 0.175)
	panel_style.border_color = Color(0.24, 0.30, 0.40)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(8)
	panel_style.set_content_margin_all(10)
	control_panel.add_theme_stylebox_override("panel", panel_style)
	left_panel.add_child(control_panel)

	var ctrl_vbox := VBoxContainer.new()
	ctrl_vbox.add_theme_constant_override("separation", 6)
	control_panel.add_child(ctrl_vbox)

	# 行1: デッキ選択と新規作成
	var profile_row := HBoxContainer.new()
	profile_row.add_theme_constant_override("separation", 6)
	ctrl_vbox.add_child(profile_row)

	var profile_label := Label.new()
	profile_label.text = "デッキ"
	profile_label.custom_minimum_size = Vector2(56, 0)
	profile_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	profile_label.add_theme_font_size_override("font_size", 13)
	profile_row.add_child(profile_label)

	profile_selector = OptionButton.new()
	profile_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_selector.focus_mode = Control.FOCUS_NONE
	profile_selector.item_selected.connect(_on_profile_selected)
	profile_row.add_child(profile_selector)

	var new_deck_button := Button.new()
	new_deck_button.text = "+ 新規作成"
	new_deck_button.tooltip_text = "新しい空のデッキを作成する"
	new_deck_button.custom_minimum_size = Vector2(96, 30)
	new_deck_button.focus_mode = Control.FOCUS_NONE
	new_deck_button.add_theme_font_size_override("font_size", 12)
	_apply_button_style(new_deck_button, Color(0.12, 0.16, 0.24), Color(0.35, 0.45, 0.60), Color(0.60, 0.78, 1.0))
	new_deck_button.pressed.connect(_create_new_deck)
	profile_row.add_child(new_deck_button)

	# 行2: デッキ名変更
	var deck_name_row := HBoxContainer.new()
	deck_name_row.add_theme_constant_override("separation", 6)
	ctrl_vbox.add_child(deck_name_row)

	var deck_name_label := Label.new()
	deck_name_label.text = "名前"
	deck_name_label.custom_minimum_size = Vector2(56, 0)
	deck_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	deck_name_label.add_theme_font_size_override("font_size", 13)
	deck_name_row.add_child(deck_name_label)

	deck_name_edit = LineEdit.new()
	deck_name_edit.placeholder_text = "例：攻撃型デッキ"
	deck_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_name_edit.text_submitted.connect(func(_t: String): _rename_active_deck())
	deck_name_row.add_child(deck_name_edit)

	var rename_button := Button.new()
	rename_button.text = "名前変更"
	rename_button.tooltip_text = "入力した名前にデッキ名を変更する"
	rename_button.custom_minimum_size = Vector2(96, 30)
	rename_button.focus_mode = Control.FOCUS_NONE
	rename_button.add_theme_font_size_override("font_size", 12)
	_apply_button_style(rename_button, Color(0.12, 0.16, 0.24), Color(0.35, 0.45, 0.60), Color(0.60, 0.78, 1.0))
	rename_button.pressed.connect(_rename_active_deck)
	deck_name_row.add_child(rename_button)

	# 行3: 編集モード切替（メインデッキ／成デッキ）
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	ctrl_vbox.add_child(mode_row)

	main_mode_button = Button.new()
	main_mode_button.text = "メインデッキ編集（兵・壁・罠）"
	main_mode_button.toggle_mode = true
	main_mode_button.custom_minimum_size = Vector2(0, 32)
	main_mode_button.focus_mode = Control.FOCUS_NONE
	main_mode_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_mode_button.add_theme_font_size_override("font_size", 13)
	main_mode_button.pressed.connect(_on_main_mode_pressed)
	mode_row.add_child(main_mode_button)

	promotion_mode_button = Button.new()
	promotion_mode_button.text = "成デッキ編集（成カード）"
	promotion_mode_button.toggle_mode = true
	promotion_mode_button.custom_minimum_size = Vector2(0, 32)
	promotion_mode_button.focus_mode = Control.FOCUS_NONE
	promotion_mode_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	promotion_mode_button.add_theme_font_size_override("font_size", 13)
	promotion_mode_button.pressed.connect(_on_promotion_mode_pressed)
	mode_row.add_child(promotion_mode_button)

	# 行4: リアルタイム自動検証ステータス
	validation_label = Label.new()
	validation_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	validation_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	validation_label.add_theme_font_size_override("font_size", 12)
	ctrl_vbox.add_child(validation_label)

	# 所持カード一覧ヘッダー
	var pool_heading := HBoxContainer.new()
	pool_heading.add_theme_constant_override("separation", 8)
	left_panel.add_child(pool_heading)

	available_title = Label.new()
	available_title.text = "所持カード一覧"
	available_title.add_theme_font_size_override("font_size", 15)
	available_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool_heading.add_child(available_title)

	var instructions := Label.new()
	instructions.text = "クリック／D&Dで追加"
	instructions.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	instructions.add_theme_font_size_override("font_size", 11)
	instructions.modulate = Color(0.70, 0.78, 0.90)
	pool_heading.add_child(instructions)

	pool_drop_zone = _make_drop_zone("pool", "main", Vector2(0, 0))
	pool_drop_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool_drop_zone.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_child(pool_drop_zone)

	var pool_scroll := ScrollContainer.new()
	pool_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pool_drop_zone.add_child(pool_scroll)

	active_available_list = HFlowContainer.new()
	active_available_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	active_available_list.add_theme_constant_override("h_separation", 5)
	active_available_list.add_theme_constant_override("v_separation", 5)
	active_available_list.mouse_filter = Control.MOUSE_FILTER_PASS
	pool_scroll.add_child(active_available_list)


func _build_right_panel(parent: HBoxContainer) -> void:
	var right_panel := VBoxContainer.new()
	right_panel.custom_minimum_size = Vector2(380, 0)
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.32
	right_panel.add_theme_constant_override("separation", 4)
	parent.add_child(right_panel)

	# 狭いウィンドウでも2つのデッキを確認できるようスクロールコンテナを備える
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_panel.add_child(right_scroll)

	var right_content := VBoxContainer.new()
	right_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_content.add_theme_constant_override("separation", 6)
	right_scroll.add_child(right_content)

	# メインデッキ領域ヘッダー
	var main_header := HBoxContainer.new()
	main_header.add_theme_constant_override("separation", 8)
	right_content.add_child(main_header)

	main_title_label = Label.new()
	main_title_label.text = "メインデッキ（20枚）"
	main_title_label.add_theme_font_size_override("font_size", 15)
	main_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_header.add_child(main_title_label)

	main_switch_button = Button.new()
	main_switch_button.text = "一覧を表示"
	main_switch_button.custom_minimum_size = Vector2(90, 24)
	main_switch_button.focus_mode = Control.FOCUS_NONE
	main_switch_button.add_theme_font_size_override("font_size", 11)
	main_switch_button.pressed.connect(_on_main_mode_pressed)
	main_header.add_child(main_switch_button)

	main_summary_label = Label.new()
	main_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	main_summary_label.add_theme_font_size_override("font_size", 14)
	main_header.add_child(main_summary_label)

	main_deck_drop_zone = _make_drop_zone("deck", "main", Vector2(0, _deck_zone_min_height(4)))
	main_deck_drop_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_deck_drop_zone.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_content.add_child(main_deck_drop_zone)

	main_deck_list = GridContainer.new()
	main_deck_list.columns = 5
	main_deck_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_deck_list.add_theme_constant_override("h_separation", GRID_GAP)
	main_deck_list.add_theme_constant_override("v_separation", GRID_GAP)
	main_deck_list.mouse_filter = Control.MOUSE_FILTER_PASS
	main_deck_drop_zone.add_child(main_deck_list)

	# 成デッキ領域ヘッダー
	var promotion_header := HBoxContainer.new()
	promotion_header.add_theme_constant_override("separation", 8)
	right_content.add_child(promotion_header)

	promotion_title_label = Label.new()
	promotion_title_label.text = "成デッキ（5枚）"
	promotion_title_label.add_theme_font_size_override("font_size", 15)
	promotion_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	promotion_header.add_child(promotion_title_label)

	promotion_switch_button = Button.new()
	promotion_switch_button.text = "一覧を表示"
	promotion_switch_button.custom_minimum_size = Vector2(90, 24)
	promotion_switch_button.focus_mode = Control.FOCUS_NONE
	promotion_switch_button.add_theme_font_size_override("font_size", 11)
	promotion_switch_button.pressed.connect(_on_promotion_mode_pressed)
	promotion_header.add_child(promotion_switch_button)

	promotion_summary_label = Label.new()
	promotion_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	promotion_summary_label.add_theme_font_size_override("font_size", 14)
	promotion_header.add_child(promotion_summary_label)

	promotion_deck_drop_zone = _make_drop_zone("deck", "promotion", Vector2(0, _deck_zone_min_height(1)))
	promotion_deck_drop_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	promotion_deck_drop_zone.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_content.add_child(promotion_deck_drop_zone)

	promotion_deck_list = GridContainer.new()
	promotion_deck_list.columns = 5
	promotion_deck_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	promotion_deck_list.add_theme_constant_override("h_separation", GRID_GAP)
	promotion_deck_list.add_theme_constant_override("v_separation", GRID_GAP)
	promotion_deck_list.mouse_filter = Control.MOUSE_FILTER_PASS
	promotion_deck_drop_zone.add_child(promotion_deck_list)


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


func _deck_zone_min_height(rows: int) -> float:
	# rows はカード枚数ではなくグリッドの行数
	# DeckCardTile の最小高さと DropZone の余白を含めて算出する
	var tile_height: float = DECK_TILE_SIZE.y + 8.0
	return rows * tile_height + maxi(0, rows - 1) * GRID_GAP + 10.0


func _make_drop_zone(zone_type: String, list_type: String, minimum_size: Vector2) -> Control:
	var zone = DropZoneScript.new()
	zone.zone_type = zone_type
	zone.list_type = list_type
	zone.deck_builder = self
	zone.custom_minimum_size = minimum_size
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return zone


func _on_back_to_title_pressed() -> void:
	if has_unsaved_changes:
		_show_unsaved_dialog()
	else:
		_return_to_title()


func _return_to_title() -> void:
	if not ResourceLoader.exists(TITLE_SCENE_PATH):
		save_status_label.text = "タイトルシーンが見つかりません：%s" % TITLE_SCENE_PATH
		return
	var error := get_tree().change_scene_to_file(TITLE_SCENE_PATH)
	if error != OK:
		save_status_label.text = "タイトル画面への移動に失敗しました（エラーコード：%d）。" % error


func _set_unsaved_state(unsaved: bool) -> void:
	has_unsaved_changes = unsaved
	if save_button != null:
		save_button.text = "全デッキを保存 *" if unsaved else "全デッキを保存"
		if unsaved:
			_apply_button_style(save_button, Color(0.24, 0.20, 0.10), Color(1.0, 0.78, 0.25), Color(1.0, 0.90, 0.45), 2)
		else:
			_apply_button_style(save_button, Color(0.14, 0.20, 0.30), Color(0.84, 0.65, 0.30), Color(1.0, 0.82, 0.45), 2)


func _on_main_mode_pressed() -> void:
	_set_edit_mode("main")


func _on_promotion_mode_pressed() -> void:
	_set_edit_mode("promotion")


func _set_edit_mode(new_mode: String) -> void:
	if new_mode != "main" and new_mode != "promotion":
		return
	editing_mode = new_mode
	_update_mode_visuals()
	_refresh_pool()
	_update_realtime_validation()


func _update_mode_visuals() -> void:
	var is_main := (editing_mode == "main")
	if main_mode_button != null:
		main_mode_button.button_pressed = is_main
	if promotion_mode_button != null:
		promotion_mode_button.button_pressed = not is_main
	if pool_drop_zone != null:
		pool_drop_zone.list_type = editing_mode
	if available_title != null:
		available_title.text = "所持カード一覧（兵・壁・罠）" if is_main else "所持成カード一覧（成）"

	# 右側ヘッダーの表示切替とアクティブ強調
	if main_title_label != null:
		main_title_label.text = "メインデッキ（編集中・20枚）" if is_main else "メインデッキ（20枚・右クリック／クリックで削除）"
		main_title_label.add_theme_color_override("font_color", Color(0.95, 0.80, 0.40) if is_main else Color(0.85, 0.88, 0.95))
	if main_switch_button != null:
		main_switch_button.visible = not is_main

	if promotion_title_label != null:
		promotion_title_label.text = "成デッキ（編集中・5枚）" if not is_main else "成デッキ（5枚）"
		promotion_title_label.add_theme_color_override("font_color", Color(0.95, 0.80, 0.40) if not is_main else Color(0.85, 0.88, 0.95))
	if promotion_switch_button != null:
		promotion_switch_button.visible = is_main


func _on_profile_selected(index: int) -> void:
	if index < 0 or index >= profile_selector.item_count:
		return
	var next_id := str(profile_selector.get_item_metadata(index))
	if next_id.is_empty() or not profiles.has(next_id) or next_id == active_profile_id:
		return
	_store_editing_profile()
	active_profile_id = next_id
	_load_profile_into_editor()
	_refresh_all()
	save_status_label.text = "「%s」を編集中です。" % str(profiles[active_profile_id].get("name", active_profile_id))


func _refresh_profile_selector() -> void:
	if profile_selector == null:
		return
	profile_selector.clear()
	var ids: Array[String] = DeckLibrary.ordered_deck_ids(profiles)
	for deck_id in ids:
		var profile: Dictionary = profiles[deck_id]
		profile_selector.add_item(str(profile.get("name", deck_id)))
		profile_selector.set_item_metadata(profile_selector.item_count - 1, deck_id)
		if deck_id == active_profile_id:
			profile_selector.select(profile_selector.item_count - 1)


func _update_deck_name_field() -> void:
	if deck_name_edit == null:
		return
	var profile: Dictionary = profiles.get(active_profile_id, {})
	deck_name_edit.text = str(profile.get("name", ""))


func _rename_active_deck() -> void:
	var new_name := deck_name_edit.text.strip_edges()
	if new_name.is_empty():
		save_status_label.text = "デッキ名を入力してください。"
		return
	for deck_id in profiles.keys():
		if str(deck_id) != active_profile_id and str(profiles[deck_id].get("name", "")) == new_name:
			save_status_label.text = "同じ名前のデッキが既にあります。別の名前を指定してください。"
			return
	_store_editing_profile()
	profiles[active_profile_id]["name"] = new_name
	_refresh_profile_selector()
	_update_deck_name_field()
	_set_unsaved_state(true)
	save_status_label.text = "デッキ名を「%s」に変更しました。（未保存）" % new_name


func _create_new_deck() -> void:
	_store_editing_profile()
	var new_name := deck_name_edit.text.strip_edges()
	if new_name.is_empty() or new_name == str(profiles.get(active_profile_id, {}).get("name", "")):
		new_name = "デッキ%d" % (profiles.size() + 1)
	var base_name := new_name
	var suffix := 2
	while _deck_name_exists(new_name):
		new_name = "%s %d" % [base_name, suffix]
		suffix += 1
	var number := 1
	var new_id := "deck_%d" % number
	while profiles.has(new_id):
		number += 1
		new_id = "deck_%d" % number
	profiles[new_id] = {"name": new_name, "main_deck": [], "promotion_deck": []}
	active_profile_id = new_id
	_load_profile_into_editor()
	_refresh_profile_selector()
	_refresh_all()
	_update_deck_name_field()
	_set_unsaved_state(true)
	save_status_label.text = "空の「%s」を作成しました。（未保存）" % new_name


func _deck_name_exists(deck_name: String) -> bool:
	for profile in profiles.values():
		if str(profile.get("name", "")) == deck_name:
			return true
	return false


func _refresh_all() -> void:
	_refresh_main_deck()
	_refresh_promotion_deck()
	_refresh_pool()
	_update_mode_visuals()
	_update_realtime_validation()


func _refresh_pool() -> void:
	_clear_container(active_available_list)
	if editing_mode == "main":
		for card_name in CardDatabase.get_card_names_for_categories(["兵", "壁", "罠"]):
			var card: Dictionary = CardDatabase.get_card(card_name)
			if card.is_empty() or not ["兵", "壁", "罠"].has(str(card.get("category", ""))):
				continue
			var count := _count_card(main_deck, card_name)
			var max_copies := int(card.get("max_copies", 2))
			var tile = _make_card_tile(
				card_name, card, "pool", "main", -1,
				"採用 %d" % count, POOL_TILE_SIZE
			)
			tile.disabled = main_deck.size() >= 20 or (max_copies >= 0 and count >= max_copies)
			active_available_list.add_child(tile)
	else:
		for card_name in CardDatabase.get_card_names_for_categories(["成"]):
			var card: Dictionary = CardDatabase.get_card(card_name)
			if card.is_empty() or str(card.get("category", "")) != "成":
				continue
			var count := _count_card(promotion_deck, card_name)
			var max_copies := int(card.get("max_copies", 2))
			var tile = _make_card_tile(
				card_name, card, "pool", "promotion", -1,
				"採用 %d" % count, POOL_TILE_SIZE
			)
			tile.disabled = promotion_deck.size() >= 5 or (max_copies >= 0 and count >= max_copies)
			active_available_list.add_child(tile)


func _refresh_main_deck() -> void:
	_clear_container(main_deck_list)
	var display_indices := _sorted_display_indices(main_deck)
	for source_index in display_indices:
		var card_name: String = main_deck[source_index]
		var card: Dictionary = CardDatabase.get_card(card_name)
		var tile = _make_card_tile(card_name, card, "deck", "main", source_index, "", DECK_TILE_SIZE)
		main_deck_list.add_child(tile)

	# 常に20マスを維持して 5列×4行 のレイアウトを固定する
	for _i in range(main_deck.size(), 20):
		main_deck_list.add_child(_make_empty_slot(DECK_TILE_SIZE))

	var total_cost := _get_total_cost(main_deck)
	main_summary_label.text = "%d/20枚　コスト %d/20" % [main_deck.size(), total_cost]
	if total_cost > 20:
		main_summary_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.40))
	elif main_deck.size() == 20:
		main_summary_label.add_theme_color_override("font_color", Color(0.45, 0.90, 0.55))
	else:
		main_summary_label.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))


func _refresh_promotion_deck() -> void:
	_clear_container(promotion_deck_list)
	var display_indices := _sorted_display_indices(promotion_deck)
	for source_index in display_indices:
		var card_name: String = promotion_deck[source_index]
		var card: Dictionary = CardDatabase.get_card(card_name)
		var tile = _make_card_tile(card_name, card, "deck", "promotion", source_index, "", DECK_TILE_SIZE)
		promotion_deck_list.add_child(tile)

	# 常に5マスを維持して 5列×1行 のレイアウトを固定する
	for _i in range(promotion_deck.size(), 5):
		promotion_deck_list.add_child(_make_empty_slot(DECK_TILE_SIZE))

	promotion_summary_label.text = "%d/5枚" % promotion_deck.size()
	if promotion_deck.size() == 5:
		promotion_summary_label.add_theme_color_override("font_color", Color(0.45, 0.90, 0.55))
	else:
		promotion_summary_label.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))


func _make_empty_slot(tile_size: Vector2) -> Control:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(tile_size.x + 6.0, tile_size.y + 8.0)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.11, 0.16, 0.42)
	style.border_color = Color(0.29, 0.34, 0.42, 0.78)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	slot.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = "空き"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.modulate = Color(0.46, 0.51, 0.60)
	label.add_theme_font_size_override("font_size", 10)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(label)
	return slot


func _make_card_tile(
	card_name: String,
	card: Dictionary,
	source_zone: String,
	list_type: String,
	source_index: int,
	count_text: String,
	tile_size: Vector2
):
	var texture: Texture2D = _get_card_texture(card_name)
	var tile = CardTileScript.new()
	tile.setup(card_name, card, texture, source_zone, list_type, source_index, count_text, tile_size)
	tile.clicked.connect(_on_card_tile_clicked)
	return tile


func _get_card_texture(card_name: String) -> Texture2D:
	if card_texture_cache.has(card_name):
		var cached = card_texture_cache[card_name]
		if cached is Texture2D:
			return cached
		return null

	var card: Dictionary = CardDatabase.get_card(card_name)
	var image_path := str(card.get("image_path", ""))
	if image_path.is_empty():
		card_texture_cache[card_name] = null
		return null
	if not ResourceLoader.exists(image_path):
		card_texture_cache[card_name] = null
		return null

	var loaded_resource: Resource = load(image_path)
	if loaded_resource is Texture2D:
		var texture := loaded_resource as Texture2D
		card_texture_cache[card_name] = texture
		return texture

	card_texture_cache[card_name] = null
	return null


func _sorted_display_indices(card_names: Array[String]) -> Array[int]:
	var indices: Array[int] = []
	for i in range(card_names.size()):
		indices.append(i)
	indices.sort_custom(func(a: int, b: int) -> bool:
		var card_a: Dictionary = CardDatabase.get_card(card_names[a])
		var card_b: Dictionary = CardDatabase.get_card(card_names[b])
		var order_a := int(card_a.get("sort_order", 9999))
		var order_b := int(card_b.get("sort_order", 9999))
		if order_a == order_b:
			if card_names[a] == card_names[b]:
				return a < b
			return card_names[a] < card_names[b]
		return order_a < order_b
	)
	return indices


func _on_card_tile_clicked(card_name: String, source_zone: String, list_type: String, source_index: int) -> void:
	if source_zone == "pool":
		_add_card_to_deck(card_name, list_type)
	else:
		_remove_card_from_deck(source_index, list_type)


func can_accept_card_drop(target_zone: String, target_list_type: String, data: Variant) -> bool:
	if not (data is Dictionary):
		return false
	var source_zone := str(data.get("source_zone", ""))
	var source_list_type := str(data.get("list_type", ""))
	if source_list_type != target_list_type:
		return false
	if target_zone == "deck" and source_zone == "pool":
		return true
	if target_zone == "pool" and source_zone == "deck":
		return true
	return false


func process_card_drop(target_zone: String, target_list_type: String, data: Variant) -> void:
	if not can_accept_card_drop(target_zone, target_list_type, data):
		return
	var card_name := str(data.get("card_name", ""))
	var source_zone := str(data.get("source_zone", ""))
	var source_index := int(data.get("source_index", -1))
	if target_zone == "deck" and source_zone == "pool":
		_add_card_to_deck(card_name, target_list_type)
	elif target_zone == "pool" and source_zone == "deck":
		_remove_card_from_deck(source_index, target_list_type)


func _add_card_to_deck(card_name: String, list_type: String) -> void:
	var card: Dictionary = CardDatabase.get_card(card_name)
	if card.is_empty():
		return
	var target_deck: Array[String] = main_deck if list_type == "main" else promotion_deck
	var max_cards: int = 20 if list_type == "main" else 5
	if target_deck.size() >= max_cards:
		save_status_label.text = "このデッキは%d枚までです。" % max_cards
		return
	var category := str(card.get("category", ""))
	if list_type == "main" and not ["兵", "壁", "罠"].has(category):
		return
	if list_type == "promotion" and category != "成":
		return
	var max_copies := int(card.get("max_copies", 2))
	var current_copies := _count_card(target_deck, card_name)
	if max_copies >= 0 and current_copies >= max_copies:
		save_status_label.text = "%sは同名上限%d枚までです。" % [card_name, max_copies]
		return

	target_deck.append(card_name)
	_store_editing_profile()
	_set_unsaved_state(true)
	if list_type == "main":
		_refresh_main_deck()
	else:
		_refresh_promotion_deck()
	_refresh_pool()
	_update_realtime_validation()


func _remove_card_from_deck(source_index: int, list_type: String) -> void:
	var target_deck: Array[String] = main_deck if list_type == "main" else promotion_deck
	if source_index < 0 or source_index >= target_deck.size():
		return
	target_deck.remove_at(source_index)
	_store_editing_profile()
	_set_unsaved_state(true)
	if list_type == "main":
		_refresh_main_deck()
	else:
		_refresh_promotion_deck()
	_refresh_pool()
	_update_realtime_validation()


# 現在のメインデッキと成デッキ双方の構築条件を自動でリアルタイム検証する
func _update_realtime_validation() -> void:
	if validation_label == null:
		return
	var main_res: Dictionary = DeckRules.validate_main_deck(main_deck)
	var promo_res: Dictionary = DeckRules.validate_promotion_deck(promotion_deck)
	var main_ok := bool(main_res.get("valid", false))
	var promo_ok := bool(promo_res.get("valid", false))

	if main_ok and promo_ok:
		validation_label.text = "✓ 構築条件OK（対局で使用可能）"
		validation_label.add_theme_color_override("font_color", Color(0.45, 0.90, 0.55))
		return

	var errors := PackedStringArray()
	if not main_ok:
		for e in main_res.get("errors", []):
			errors.append("[メイン] " + str(e))
	if not promo_ok:
		for e in promo_res.get("errors", []):
			errors.append("[成] " + str(e))
	validation_label.text = "！ " + " ／ ".join(errors)
	validation_label.add_theme_color_override("font_color", Color(1.0, 0.65, 0.35))


func _get_total_cost(card_names: Array[String]) -> int:
	var total := 0
	for card_name in card_names:
		var card: Dictionary = CardDatabase.get_card(card_name)
		total += int(card.get("deckcost", 0))
	return total


func _count_card(card_names: Array[String], target_name: String) -> int:
	var count := 0
	for card_name in card_names:
		if card_name == target_name:
			count += 1
	return count


func _clear_container(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _store_editing_profile() -> void:
	var existing: Dictionary = profiles.get(active_profile_id, {})
	profiles[active_profile_id] = {
		"name": str(existing.get("name", active_profile_id)),
		"main_deck": main_deck.duplicate(),
		"promotion_deck": promotion_deck.duplicate()
	}


func _load_profile_into_editor() -> void:
	var profile: Dictionary = profiles.get(active_profile_id, {"name": active_profile_id, "main_deck": [], "promotion_deck": []})
	main_deck.clear()
	for raw_name in profile.get("main_deck", []):
		main_deck.append(str(raw_name))
	promotion_deck.clear()
	for raw_name in profile.get("promotion_deck", []):
		promotion_deck.append(str(raw_name))
	_update_deck_name_field()


func _save_decks() -> bool:
	_store_editing_profile()
	var result: Dictionary = DeckLibrary.save_library(profiles, active_profile_id)
	if not bool(result.get("ok", false)):
		save_status_label.text = "保存できませんでした：%s" % str(result.get("error", "不明なエラー"))
		return false
	_set_unsaved_state(false)
	save_status_label.text = "%d組のデッキを保存しました。" % profiles.size()
	return true


func _load_decks() -> void:
	var loaded_library: Dictionary = DeckLibrary.load_library()
	if not bool(loaded_library.get("valid", false)):
		save_status_label.text = str(loaded_library.get("message", "保存データを読み込めませんでした。"))
		return
	profiles = loaded_library.get("decks", DeckLibrary.default_decks())
	active_profile_id = str(loaded_library.get("last_selected_deck_id", "deck_1"))
	if not profiles.has(active_profile_id):
		active_profile_id = DeckLibrary.ordered_deck_ids(profiles)[0]
	_refresh_profile_selector()
	_load_profile_into_editor()
	_refresh_all()
	_set_unsaved_state(false)
	save_status_label.text = str(loaded_library.get("message", "保存デッキを読み込みました。"))


# 未保存の変更がある状態でタイトルへ戻る際の確認ダイアログを表示する
func _show_unsaved_dialog() -> void:
	if unsaved_dialog_layer != null:
		return

	unsaved_dialog_layer = CanvasLayer.new()
	unsaved_dialog_layer.layer = 180
	add_child(unsaved_dialog_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.82)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			_hide_unsaved_dialog()
	)
	unsaved_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 190)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.12, 0.18, 0.98)
	style.border_color = Color(0.84, 0.65, 0.30)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "未保存の変更があります"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.40))
	vbox.add_child(title)

	var desc := Label.new()
	desc.text = "変更を保存せずにタイトル画面へ戻ると、未保存の編集内容が失われます。"
	desc.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	desc.custom_minimum_size.x = 400.0
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", 13)
	desc.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98))
	vbox.add_child(desc)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var discard_btn := Button.new()
	discard_btn.text = "保存せず戻る"
	discard_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	discard_btn.custom_minimum_size = Vector2(0, 40)
	discard_btn.focus_mode = Control.FOCUS_NONE
	_apply_button_style(discard_btn, Color(0.24, 0.12, 0.14), Color(0.70, 0.35, 0.35), Color(1.0, 0.50, 0.50))
	discard_btn.pressed.connect(func():
		_hide_unsaved_dialog()
		_return_to_title()
	)
	btn_row.add_child(discard_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "キャンセル"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_btn.custom_minimum_size = Vector2(0, 40)
	cancel_btn.focus_mode = Control.FOCUS_NONE
	_apply_button_style(cancel_btn, Color(0.12, 0.15, 0.22), Color(0.40, 0.45, 0.55), Color(0.65, 0.72, 0.85))
	cancel_btn.pressed.connect(_hide_unsaved_dialog)
	btn_row.add_child(cancel_btn)

	var save_back_btn := Button.new()
	save_back_btn.text = "保存して戻る"
	save_back_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_back_btn.custom_minimum_size = Vector2(0, 40)
	save_back_btn.focus_mode = Control.FOCUS_NONE
	_apply_button_style(save_back_btn, Color(0.14, 0.22, 0.34), Color(0.84, 0.65, 0.30), Color(1.0, 0.85, 0.45), 2)
	save_back_btn.pressed.connect(func():
		if _save_decks():
			_hide_unsaved_dialog()
			_return_to_title()
		else:
			_hide_unsaved_dialog()
	)
	btn_row.add_child(save_back_btn)


func _hide_unsaved_dialog() -> void:
	if unsaved_dialog_layer != null:
		unsaved_dialog_layer.queue_free()
		unsaved_dialog_layer = null


# 操作ヘルプダイアログを表示する
func _show_help_dialog() -> void:
	if help_dialog_layer != null:
		return

	help_dialog_layer = CanvasLayer.new()
	help_dialog_layer.layer = 180
	add_child(help_dialog_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.82)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			_hide_help_dialog()
	)
	help_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 460)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.10, 0.16)
	panel_style.border_color = Color(0.42, 0.50, 0.65)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var header_hbox := HBoxContainer.new()
	vbox.add_child(header_hbox)

	var title_lbl := Label.new()
	title_lbl.text = "デッキ構築 操作ヘルプ＆構築ルール"
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hbox.add_child(title_lbl)

	var close_btn := Button.new()
	close_btn.text = "閉じる (Esc)"
	close_btn.custom_minimum_size = Vector2(95, 32)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.pressed.connect(_hide_help_dialog)
	header_hbox.add_child(close_btn)

	var sep := HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.25, 0.30, 0.40))
	vbox.add_child(sep)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var help_text := Label.new()
	help_text.text = """【デッキ構築のルール】
・メインデッキ：ちょうど20枚、デッキコスト合計20以内（兵・壁・罠から編成）
・成デッキ：ちょうど5枚（成カードから編成）
・同名カード上限：各カードに設定された最大枚数まで（基本2枚、歩兵など一部例外あり）

【画面の操作方法】
・カードの追加：左下の所持カード一覧からカードをクリック、または右側のデッキ枠へドラッグ＆ドロップ
・カードの削除：右側のデッキ内のカードをクリック、または左側の一覧へドラッグ＆ドロップ
・編集モード切替：「メインデッキ編集」「成デッキ編集」ボタン、または右側ヘッダーの「一覧を表示」ボタンで切替
・名前の変更：デッキ名を入力後「名前変更」ボタン（または入力欄でEnterキー）
・デッキの保存：変更後は画面右上の「全デッキを保存」ボタンで保存できます（未保存の変更がある場合は「*」が表示されます）"""
	help_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	help_text.custom_minimum_size.x = 500.0
	help_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_text.add_theme_font_size_override("font_size", 13)
	help_text.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98))
	scroll.add_child(help_text)


func _hide_help_dialog() -> void:
	if help_dialog_layer != null:
		help_dialog_layer.queue_free()
		help_dialog_layer = null


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if unsaved_dialog_layer != null:
			_hide_unsaved_dialog()
			get_viewport().set_input_as_handled()
		elif help_dialog_layer != null:
			_hide_help_dialog()
			get_viewport().set_input_as_handled()
