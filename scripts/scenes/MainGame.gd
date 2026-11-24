
# ==================================================
# ファイル名: MainGame.gd
# 概要: 対局の全般進行（盤面描画・手札管理・コスト/備蓄計算・駒移動・召喚・罠処理・画面共有モード・P2Pルームマッチ）を統括するメインゲームシーンクラスである
# ==================================================

extends Node2D

const CardDatabase = preload("res://scripts/core/CardDatabase.gd")
const MovementRules = preload("res://scripts/rules/MovementRules.gd")
const WallRules = preload("res://scripts/rules/WallRules.gd")
const SummonRules = preload("res://scripts/rules/SummonRules.gd")
const TrapRules = preload("res://scripts/rules/TrapRules.gd")
const AttackRules = preload("res://scripts/rules/AttackRules.gd")
const CardEffects = preload("res://scripts/core/CardEffects.gd")
const CheckRules = preload("res://scripts/rules/CheckRules.gd")
const DeckRules = preload("res://scripts/core/DeckRules.gd")
const DeckLibrary = preload("res://scripts/core/DeckLibrary.gd")
const PromotionChoiceDialog = preload("res://scripts/scenes/PromotionChoiceDialog.gd")
const CPUPlayer = preload("res://scripts/ai/CPUPlayer.gd")
const BoardEvaluator = preload("res://scripts/ai/BoardEvaluator.gd")
const JP_FONT = preload("res://assets/fonts/NotoSansJP_Bold.tres")

const BOARD_SIZE: int = 9
# 段番号の漢数字表記
const RANK_KANJI: Array[String] = [
	"一", "二", "三", "四", "五",
	"六", "七", "八", "九"
]
const CELL_SIZE: float = 56.0
const BOARD_ORIGIN: Vector2 = Vector2(80.0, 130.0)
# 手札カードの表示設定
const HAND_CARD_SIZE: Vector2 = Vector2(120.0, 168.0)
const HAND_CARD_GAP: float = 8.0
const HAND_CARD_ORIGIN: Vector2 = Vector2(604.0, 155.0)
const USE_TEST_SETUP: bool = false
# 備蓄可能な最大コスト数である
const MAX_RESERVES: int = 3

var pieces: Dictionary = {}
var hands: Array = [[], []]
var decks: Array = [[], []]
# 墓地に送られた駒を記録する（手札には戻さない）。
var graveyard: Array[Dictionary] = []
var card_texture_cache: Dictionary = {}

## 画面共有テスト用モード。Trueの場合は先手・後手選択および手札非表示/コンソール出力となる
@export var shared_test_mode: bool = false
var local_test_player: int = 0
var side_selection_complete: bool = false
var side_selection_layer: CanvasLayer
var self_deck_selector: OptionButton
var opponent_deck_selector: OptionButton
var side_choice_buttons: Array[Button] = []
var pending_discard_hand_number: int = 0
var game_initialized: bool = false

# タッチ・マウス操作用のHUDボタン
var action_ui_layer: CanvasLayer
var end_turn_button: Button
var cancel_button: Button
var context_action_button: Button
var help_button: Button
var promotion_deck_button: Button
var battle_log_button: Button

# UIダイアログおよび情報表示レイヤー
var help_dialog_layer: CanvasLayer
var promotion_deck_dialog_layer: CanvasLayer
var battle_log_dialog_layer: CanvasLayer

# 対局ログ（直近の行動履歴）および直前移動マス
var battle_logs: Array[Dictionary] = []
var last_move_from: Vector2i = Vector2i(-1, -1)
var last_move_to: Vector2i = Vector2i(-1, -1)

# P2P通信対局用の同期フラグ
var _is_remote_action: bool = false
var _p2p_disconnected: bool = false
var _p2p_scene_ready_sent: bool = false
var _p2p_opponent_scene_ready: bool = false
var p2p_overlay_layer: CanvasLayer
var p2p_overlay_label: Label
var disconnect_dialog_layer: CanvasLayer
var reconnect_dialog_layer: CanvasLayer
var reconnect_timer_label: Label
var reconnect_update_timer: Timer
var game_over_dialog_layer: CanvasLayer

# CPU対局関連の制御状態
var is_cpu_match: bool = false
var cpu_difficulty: String = "normal"
var human_player_id: int = 0
var cpu_player_id: int = 1
var cpu_player_instance: CPUPlayer = null
var is_cpu_thinking: bool = false

# 対局設定ダイアログ用のUI要素
var match_mode_cpu_button: Button
var match_mode_local_button: Button
var cpu_difficulty_selector: OptionButton
var player_side_selector: OptionButton
var cpu_settings_container: VBoxContainer
var is_selected_mode_cpu: bool = true

# 対局開始前に、先手・後手が使用する保存デッキを選ぶ
var deck_library: Dictionary = {}
var deck_selection_layer: CanvasLayer
var deck_selection_status_label: Label
var deck_selection_start_button: Button
var deck_selection_selectors: Array[OptionButton] = []
# 旗本などの公開情報を盤面上にも表示する。
var public_notice: String = ""

# 馬防柵の配置途中のマス
var pending_wall_square: Vector2i = Vector2i(-1, -1)

# 壁を個別に識別する番号（破壊処理で使用）
var next_wall_id: int = 1

# 動作確認用の仮デッキ。正式なカード構成ではありません。
const TEST_DECK: Array[String] = [
	"歩", "歩",
	"香", "香",
	"桂", "桂",
	"銀", "銀",
	"金", "金",
	"角", "角",
	"飛", "飛",
	"竹束", "竹束",
	"落とし穴", "落とし穴",
	"馬防柵", "馬防柵"
]
# 初期成デッキの構成（各プレイヤー5枚）
# 成デッキの構成を変える場合は、この配列を編集する
const INITIAL_PROMOTION_DECK_NAMES: Array[String] = [
	"と金", "成香", "成桂", "馬", "龍"
]

var promotion_decks: Array = [[], []]
# 保存デッキが有効な場合、対局で使う成デッキ名をここに保持する。
var active_promotion_deck_names_by_player: Array = [[], []]

# 成るかどうかの確認ダイアログ
var promotion_dialog: PromotionChoiceDialog

# 成りの判断待ちの駒とカード
var pending_promotion_square: Vector2i = Vector2i(-1, -1)
var pending_promotion_card_name: String = ""
var pending_promotion_card_names: Array[String] = []





var selected_square: Vector2i = Vector2i(-1, -1)
var current_player: int = 0
# 各プレイヤーの現在コストと備蓄
var costs: Array[int] = [0, 0]
var reserves: Array[int] = [0, 0]
var turn_counts: Array[int] = [0, 0]
var selected_hand_index: int = -1
var has_summoned_soldier: Array[bool] = [false, false]
var has_summoned_wall: Array[bool] = [false, false]
var has_summoned_trap: Array[bool] = [false, false]
var game_over: bool = false
var winner: int = -1
# 現在の手番ですでに移動したか
var has_moved_this_turn: bool = false
# 手札上限超過による破棄中か
var discard_mode: bool = false

# 新しい罠（伏兵・石落とし）の発動待ち状態。
var pending_special_trap_waiting_for_target: bool = false
var pending_special_trap_effect: String = ""
var pending_special_trap_mode: String = ""
var pending_special_trap_square: Vector2i = Vector2i(-1, -1)
var pending_special_trap_owner: int = -1
var pending_special_trap_name: String = ""
var pending_special_trap_candidates: Array[Vector2i] = []
var pending_special_trap_automatic: bool = false
var pending_special_trap_move_from: Vector2i = Vector2i(-1, -1)
var pending_special_trap_move_to: Vector2i = Vector2i(-1, -1)
var pending_special_trap_moving_piece: Dictionary = {}
var pending_special_trap_triggered_traps: Array[Vector2i] = []
var pending_special_trap_next_index: int = 0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	get_window().size = Vector2i(800, 850)
	_create_title_return_button()
	_create_action_ui_buttons()

	if P2PNetwork.is_p2p_match:
		_initialize_p2p_match()
	else:
		var loaded_library: Dictionary = DeckLibrary.load_library()
		deck_library = loaded_library.get("decks", DeckLibrary.default_decks())
		if not bool(loaded_library.get("valid", false)):
			push_warning(str(loaded_library.get("message", "保存デッキを読み込めませんでした。")))
		if shared_test_mode:
			_create_side_selection_overlay(str(loaded_library.get("last_selected_deck_id", "deck_1")))
		else:
			_create_deck_selection_overlay(str(loaded_library.get("last_selected_deck_id", "deck_1")))
	queue_redraw()


func _exit_tree() -> void:
	_hide_reconnect_overlay()
	if P2PNetwork.message_received.is_connected(_on_p2p_message_received):
		P2PNetwork.message_received.disconnect(_on_p2p_message_received)
	if P2PNetwork.connection_closed.is_connected(_on_p2p_connection_closed):
		P2PNetwork.connection_closed.disconnect(_on_p2p_connection_closed)
	if P2PNetwork.connection_reconnecting.is_connected(_on_p2p_connection_reconnecting):
		P2PNetwork.connection_reconnecting.disconnect(_on_p2p_connection_reconnecting)
	if P2PNetwork.connection_reconnected.is_connected(_on_p2p_connection_reconnected):
		P2PNetwork.connection_reconnected.disconnect(_on_p2p_connection_reconnected)


func _create_deck_selection_overlay(preferred_first_id: String) -> void:
	deck_selection_layer = CanvasLayer.new()
	deck_selection_layer.layer = 100
	add_child(deck_selection_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.035, 0.06, 0.96)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	deck_selection_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 480)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	margin.add_child(layout)

	var title := Label.new()
	title.text = "対局設定"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	layout.add_child(title)

	# モード選択タブ（CPU対戦 / ローカル2人対戦）
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	layout.add_child(mode_row)

	match_mode_cpu_button = Button.new()
	match_mode_cpu_button.text = "CPU対局"
	match_mode_cpu_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match_mode_cpu_button.custom_minimum_size = Vector2(0, 38)
	match_mode_cpu_button.pressed.connect(func(): _set_match_mode(true))
	mode_row.add_child(match_mode_cpu_button)

	match_mode_local_button = Button.new()
	match_mode_local_button.text = "ローカル2人対局"
	match_mode_local_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match_mode_local_button.custom_minimum_size = Vector2(0, 38)
	match_mode_local_button.pressed.connect(func(): _set_match_mode(false))
	mode_row.add_child(match_mode_local_button)

	# CPU対局の設定コンテナ
	cpu_settings_container = VBoxContainer.new()
	cpu_settings_container.add_theme_constant_override("separation", 10)
	layout.add_child(cpu_settings_container)

	# 難易度設定行
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 10)
	cpu_settings_container.add_child(diff_row)
	var diff_label := Label.new()
	diff_label.text = "CPUの強さ"
	diff_label.custom_minimum_size = Vector2(110, 0)
	diff_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	diff_row.add_child(diff_label)
	cpu_difficulty_selector = OptionButton.new()
	cpu_difficulty_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cpu_difficulty_selector.add_item("初級（初心者向け・ゆったり思考）")
	cpu_difficulty_selector.set_item_metadata(0, "easy")
	cpu_difficulty_selector.add_item("中級（バランス重視・手堅い指し手）")
	cpu_difficulty_selector.set_item_metadata(1, "normal")
	cpu_difficulty_selector.add_item("最強（人間が勝てない超深度探索）")
	cpu_difficulty_selector.set_item_metadata(2, "hard")
	cpu_difficulty_selector.select(1)
	diff_row.add_child(cpu_difficulty_selector)

	# 手番設定行
	var side_row := HBoxContainer.new()
	side_row.add_theme_constant_override("separation", 10)
	cpu_settings_container.add_child(side_row)
	var side_label := Label.new()
	side_label.text = "あなたの手番"
	side_label.custom_minimum_size = Vector2(110, 0)
	side_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	side_row.add_child(side_label)
	player_side_selector = OptionButton.new()
	player_side_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_side_selector.add_item("先手（先攻・盤面手前）")
	player_side_selector.set_item_metadata(0, 0)
	player_side_selector.add_item("後手（後攻・盤面反転）")
	player_side_selector.set_item_metadata(1, 1)
	player_side_selector.select(0)
	player_side_selector.item_selected.connect(_on_player_side_changed)
	side_row.add_child(player_side_selector)

	var sep := HSeparator.new()
	layout.add_child(sep)

	# デッキ選択行
	deck_selection_selectors.clear()
	var sente_selector := _make_deck_selector_row(layout, "あなたのデッキ", preferred_first_id)
	var ordered_ids: Array[String] = DeckLibrary.ordered_deck_ids(deck_library)
	var preferred_second_id := "deck_2" if ordered_ids.has("deck_2") else preferred_first_id
	var gote_selector := _make_deck_selector_row(layout, "CPUのデッキ", preferred_second_id)
	deck_selection_selectors = [sente_selector, gote_selector]

	deck_selection_status_label = Label.new()
	deck_selection_status_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	deck_selection_status_label.custom_minimum_size.x = 500.0
	deck_selection_status_label.add_theme_font_size_override("font_size", 13)
	layout.add_child(deck_selection_status_label)

	# 下部ボタン行（タイトルへ戻る／対局開始）
	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 12)
	layout.add_child(action_row)

	var back_title_button := Button.new()
	back_title_button.text = "← タイトルへ戻る"
	back_title_button.tooltip_text = "タイトル画面に戻る"
	back_title_button.custom_minimum_size = Vector2(165, 46)
	back_title_button.focus_mode = Control.FOCUS_NONE
	back_title_button.add_theme_font_size_override("font_size", 14)

	var back_style := StyleBoxFlat.new()
	back_style.bg_color = Color(0.11, 0.14, 0.20)
	back_style.border_color = Color(0.40, 0.46, 0.58)
	back_style.set_border_width_all(1)
	back_style.set_corner_radius_all(6)
	back_title_button.add_theme_stylebox_override("normal", back_style)

	var back_hover := StyleBoxFlat.new()
	back_hover.bg_color = Color(0.18, 0.22, 0.30)
	back_hover.border_color = Color(0.75, 0.82, 0.95)
	back_hover.set_border_width_all(2)
	back_hover.set_corner_radius_all(6)
	back_title_button.add_theme_stylebox_override("hover", back_hover)

	back_title_button.pressed.connect(_return_to_title)
	action_row.add_child(back_title_button)

	deck_selection_start_button = Button.new()
	deck_selection_start_button.text = "この設定で対局開始"
	deck_selection_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_selection_start_button.custom_minimum_size = Vector2(0, 46)
	deck_selection_start_button.focus_mode = Control.FOCUS_NONE
	deck_selection_start_button.add_theme_font_size_override("font_size", 16)

	var start_style := StyleBoxFlat.new()
	start_style.bg_color = Color(0.14, 0.22, 0.34)
	start_style.border_color = Color(0.84, 0.65, 0.30)
	start_style.set_border_width_all(2)
	start_style.set_corner_radius_all(6)
	deck_selection_start_button.add_theme_stylebox_override("normal", start_style)

	var start_hover := StyleBoxFlat.new()
	start_hover.bg_color = Color(0.20, 0.30, 0.45)
	start_hover.border_color = Color(1.0, 0.82, 0.45)
	start_hover.set_border_width_all(2)
	start_hover.set_corner_radius_all(6)
	deck_selection_start_button.add_theme_stylebox_override("hover", start_hover)

	deck_selection_start_button.pressed.connect(_on_match_deck_selection_confirmed)
	action_row.add_child(deck_selection_start_button)

	_set_match_mode(true)
	_on_match_deck_selection_changed(0)


# 対局モード（CPU / ローカル）の表示切り替えを行う
func _set_match_mode(is_cpu: bool) -> void:
	is_selected_mode_cpu = is_cpu
	if is_instance_valid(cpu_settings_container):
		cpu_settings_container.visible = is_cpu

	var active_color := Color(0.84, 0.65, 0.30)
	var inactive_color := Color(0.40, 0.45, 0.55)

	if is_instance_valid(match_mode_cpu_button):
		match_mode_cpu_button.add_theme_color_override("font_color", active_color if is_cpu else inactive_color)
	if is_instance_valid(match_mode_local_button):
		match_mode_local_button.add_theme_color_override("font_color", active_color if not is_cpu else inactive_color)

	_update_deck_selector_labels()
	_on_match_deck_selection_changed(0)


# 手番選択変更時のデッキラベル更新
func _on_player_side_changed(_idx: int) -> void:
	_update_deck_selector_labels()
	_on_match_deck_selection_changed(0)


# デッキ選択欄のラベル文言を状態に合わせて更新する
func _update_deck_selector_labels() -> void:
	if deck_selection_selectors.size() < 2:
		return
	var label_0: Label = deck_selection_selectors[0].get_parent().get_child(0) as Label
	var label_1: Label = deck_selection_selectors[1].get_parent().get_child(0) as Label
	if label_0 == null or label_1 == null:
		return

	if is_selected_mode_cpu:
		var side_val: int = int(player_side_selector.get_item_metadata(player_side_selector.selected))
		if side_val == 0:
			label_0.text = "あなたのデッキ"
			label_1.text = "CPUのデッキ"
		else:
			label_0.text = "CPUのデッキ"
			label_1.text = "あなたのデッキ"
	else:
		label_0.text = "先手のデッキ"
		label_1.text = "後手のデッキ"


func _make_deck_selector_row(parent: VBoxContainer, label_text: String, preferred_id: String) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(105, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var selector := OptionButton.new()
	selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for deck_id in DeckLibrary.ordered_deck_ids(deck_library):
		var profile: Dictionary = deck_library[deck_id]
		selector.add_item(str(profile.get("name", deck_id)))
		selector.set_item_metadata(selector.item_count - 1, deck_id)
	selector.item_selected.connect(_on_match_deck_selection_changed)
	row.add_child(selector)
	var selected_index := 0
	for i in range(selector.item_count):
		if str(selector.get_item_metadata(i)) == preferred_id:
			selected_index = i
			break
	if selector.item_count > 0:
		selector.select(selected_index)
	return selector


func _selected_deck_id(selector: OptionButton) -> String:
	if selector == null or selector.item_count <= 0 or selector.selected < 0:
		return ""
	return str(selector.get_item_metadata(selector.selected))


func _on_match_deck_selection_changed(_index: int) -> void:
	if deck_selection_selectors.size() < 2 or deck_selection_status_label == null:
		return
	var labels := PackedStringArray()
	var all_valid := true
	for i in range(2):
		var deck_id := _selected_deck_id(deck_selection_selectors[i])
		if deck_id.is_empty() or not deck_library.has(deck_id):
			all_valid = false
			labels.append("デッキが選択されていません。")
			continue
		var profile: Dictionary = deck_library[deck_id]
		var validation: Dictionary = DeckLibrary.validate_playable_profile(profile)
		var side_name := "先手" if i == 0 else "後手"
		if bool(validation.get("valid", false)):
			labels.append("%s「%s」：使用可能" % [side_name, str(profile.get("name", deck_id))])
		else:
			all_valid = false
			var errors := PackedStringArray()
			for error_message in validation.get("errors", []):
				errors.append(str(error_message))
			labels.append("%s「%s」：%s" % [side_name, str(profile.get("name", deck_id)), "／".join(errors)])
	deck_selection_status_label.text = "\n".join(labels)
	deck_selection_start_button.disabled = not all_valid


func _on_match_deck_selection_confirmed() -> void:
	if deck_selection_selectors.size() < 2:
		return
	var selected_profiles: Array = []
	for i in range(2):
		var deck_id := _selected_deck_id(deck_selection_selectors[i])
		if deck_id.is_empty() or not deck_library.has(deck_id):
			return
		var profile: Dictionary = deck_library[deck_id]
		var validation: Dictionary = DeckLibrary.validate_playable_profile(profile)
		if not bool(validation.get("valid", false)):
			_on_match_deck_selection_changed(0)
			return
		selected_profiles.append(profile.duplicate(true))

	# モードと難易度の設定を反映する
	if is_selected_mode_cpu:
		is_cpu_match = true
		if is_instance_valid(cpu_difficulty_selector):
			cpu_difficulty = str(cpu_difficulty_selector.get_item_metadata(cpu_difficulty_selector.selected))
		else:
			cpu_difficulty = "normal"

		if is_instance_valid(player_side_selector):
			human_player_id = int(player_side_selector.get_item_metadata(player_side_selector.selected))
		else:
			human_player_id = 0
		cpu_player_id = 1 - human_player_id
	else:
		is_cpu_match = false
		human_player_id = 0
		cpu_player_id = -1

	_initialize_match_from_profiles(selected_profiles)
	if is_instance_valid(deck_selection_layer):
		deck_selection_layer.queue_free()
	deck_selection_layer = null
	queue_redraw()


# P2Pルームマッチとして対局を初期化する
func _initialize_p2p_match() -> void:
	if not P2PNetwork.message_received.is_connected(_on_p2p_message_received):
		P2PNetwork.message_received.connect(_on_p2p_message_received)
	if not P2PNetwork.connection_closed.is_connected(_on_p2p_connection_closed):
		P2PNetwork.connection_closed.connect(_on_p2p_connection_closed)
	if not P2PNetwork.connection_reconnecting.is_connected(_on_p2p_connection_reconnecting):
		P2PNetwork.connection_reconnecting.connect(_on_p2p_connection_reconnecting)
	if not P2PNetwork.connection_reconnected.is_connected(_on_p2p_connection_reconnected):
		P2PNetwork.connection_reconnected.connect(_on_p2p_connection_reconnected)

	var startup_players: Array = [
		P2PNetwork.host_deck_profile.duplicate(true),
		P2PNetwork.guest_deck_profile.duplicate(true)
	]

	# ホストとゲストで共通の乱数シードを用いて山札の同一性を保証する
	if P2PNetwork.shared_random_seed != 0:
		seed(P2PNetwork.shared_random_seed)
		print("P2P乱数シードを適用した: %d" % P2PNetwork.shared_random_seed)

	_initialize_match_from_profiles(startup_players)
	print("P2Pルームマッチを開始した　あなたの陣営: %s" % ("先手" if P2PNetwork.local_player_id == 0 else "後手"))

	# 読み込み同期オーバーレイを表示し、相手に準備完了を送信する
	_p2p_scene_ready_sent = true
	_create_p2p_overlay("対戦相手の読み込みを待機しています...")
	_send_scene_ready_ping(0)

	if _p2p_opponent_scene_ready:
		_finish_scene_ready()


# 相手が読み込み完了するまでscene_readyをリトライ送信する
func _send_scene_ready_ping(retry_count: int) -> void:
	if _p2p_opponent_scene_ready or p2p_overlay_layer == null:
		return
	P2PNetwork.send_message({"action": "scene_ready"})
	if retry_count < 8:
		var timer := get_tree().create_timer(0.5)
		timer.timeout.connect(func(): _send_scene_ready_ping(retry_count + 1))


# P2P対局のアクションパケットを送信する
func _send_p2p_action(data: Dictionary) -> void:
	if not P2PNetwork.is_p2p_match:
		return
	if _is_remote_action:
		return
	P2PNetwork.send_message(data)


# 相手プレイヤーから受信したアクションパケットを盤面に適用する
func _on_p2p_message_received(msg: Dictionary) -> void:
	var action: String = str(msg.get("action", ""))

	# 相手から何らかのアクションパケットを受信した場合、相手は読み込み完了しているためオーバーレイを解除する
	if action != "scene_ready" and action != "scene_ready_ack":
		if not _p2p_opponent_scene_ready or p2p_overlay_layer != null:
			_p2p_opponent_scene_ready = true
			_finish_scene_ready()

	_is_remote_action = true
	match action:
		"scene_ready":
			_p2p_opponent_scene_ready = true
			# _is_remote_actionガードを回避するため直接P2PNetworkからackを送信する
			P2PNetwork.send_message({"action": "scene_ready_ack"})
			if _p2p_scene_ready_sent:
				_finish_scene_ready()
		"scene_ready_ack":
			_p2p_opponent_scene_ready = true
			if _p2p_scene_ready_sent:
				_finish_scene_ready()
		"return_to_room":
			print("相手が対戦準備ルームへ戻った")
			P2PNetwork.is_p2p_match = false
			get_tree().change_scene_to_file("res://scenes/P2PRoomLobby.tscn")
		"summon":
			var hand_idx: int = int(msg.get("hand_index", -1))
			var remote_card_name: String = str(msg.get("card_name", ""))
			var sq_arr: Array = msg.get("square", [])
			var pending_arr: Array = msg.get("pending_wall_square", [])
			if sq_arr.size() == 2:
				var sq := Vector2i(int(sq_arr[0]), int(sq_arr[1]))
				if pending_arr.size() == 2:
					pending_wall_square = Vector2i(int(pending_arr[0]), int(pending_arr[1]))
				
				# 召喚カードを手札から特定する（カード名優先で照合）
				selected_hand_index = hand_idx
				var current_hand: Array = hands[current_player]
				if not remote_card_name.is_empty():
					var matched_idx: int = -1
					if hand_idx >= 0 and hand_idx < current_hand.size() and str(current_hand[hand_idx].get("name", "")) == remote_card_name:
						matched_idx = hand_idx
					else:
						# インデックスがズレていた場合は手札内の同名カードを探す
						for i in range(current_hand.size()):
							if str(current_hand[i].get("name", "")) == remote_card_name:
								matched_idx = i
								break
					if matched_idx != -1:
						selected_hand_index = matched_idx
					elif not current_hand.is_empty():
						selected_hand_index = clampi(hand_idx, 0, current_hand.size() - 1)
				summon_piece(sq)
		"move":
			var from_arr: Array = msg.get("from", [])
			var to_arr: Array = msg.get("to", [])
			if from_arr.size() == 2 and to_arr.size() == 2:
				var from_sq := Vector2i(int(from_arr[0]), int(from_arr[1]))
				var to_sq := Vector2i(int(to_arr[0]), int(to_arr[1]))
				_execute_remote_move(from_sq, to_sq)
		"archer_attack":
			var sq_arr: Array = msg.get("square", [])
			if sq_arr.size() == 2:
				selected_square = Vector2i(int(sq_arr[0]), int(sq_arr[1]))
				_perform_archer_attack()
		"activate_trap":
			var sq_arr: Array = msg.get("square", [])
			if sq_arr.size() == 2:
				selected_square = Vector2i(int(sq_arr[0]), int(sq_arr[1]))
				_activate_selected_special_trap()
		"trap_target":
			var sq_arr: Array = msg.get("chosen_square", [])
			if sq_arr.size() == 2:
				var chosen_sq := Vector2i(int(sq_arr[0]), int(sq_arr[1]))
				_finish_pending_special_trap(chosen_sq)
		"destroy_wall":
			var from_arr: Array = msg.get("from", [])
			var wall_arr: Array = msg.get("wall", [])
			if from_arr.size() == 2 and wall_arr.size() == 2:
				var from_sq := Vector2i(int(from_arr[0]), int(from_arr[1]))
				var wall_sq := Vector2i(int(wall_arr[0]), int(wall_arr[1]))
				try_destroy_wall(from_sq, wall_sq)
		"promotion":
			var choice: String = str(msg.get("choice", ""))
			if choice.is_empty():
				_on_promotion_declined()
			else:
				_on_promotion_selected(choice)
		"discard":
			var hand_idx: int = int(msg.get("hand_index", -1))
			if hand_idx >= 0 and hand_idx < hands[current_player].size():
				hands[current_player].remove_at(hand_idx)
				queue_redraw()
		"end_turn":
			_complete_end_turn()
	_is_remote_action = false
	queue_redraw()


# 相手プレイヤーから受信した駒移動を安全に実行する
func _execute_remote_move(move_from: Vector2i, move_to: Vector2i) -> void:
	if not pieces.has(move_from):
		return
	if not spend_cost(current_player, 1):
		return
	var moving_piece: Dictionary = pieces[move_from].duplicate(true)
	var triggered_traps: Array[Vector2i] = _get_traps_triggered_by_move(
		move_from,
		move_to,
		moving_piece
	)
	if _process_traps_before_move(
		move_from,
		move_to,
		moving_piece,
		triggered_traps,
		0
	):
		return
	_complete_piece_move(move_from, move_to, moving_piece)


# 通信の一時切断・再接続待機ハンドラーである
func _on_p2p_connection_reconnecting(remaining_time: float) -> void:
	print("対戦相手との通信が一時切断された（再接続待機中: %.1f秒）" % remaining_time)
	_show_reconnect_overlay(remaining_time)
	_update_action_ui()
	queue_redraw()


# 通信再接続・復帰時のハンドラーである
func _on_p2p_connection_reconnected() -> void:
	print("対戦相手との通信が正常に復帰した")
	_hide_reconnect_overlay()
	_update_action_ui()
	queue_redraw()


# 完全切断時のハンドラーである
func _on_p2p_connection_closed() -> void:
	_hide_reconnect_overlay()
	_p2p_disconnected = true
	print("対戦相手との通信が切断された")
	_show_disconnect_dialog()
	_update_action_ui()
	queue_redraw()


# 双方のシーン読み込みが完了した際の開始処理
func _finish_scene_ready() -> void:
	if p2p_overlay_label != null:
		p2p_overlay_label.text = "対局準備完了！ 対局を開始します"
		p2p_overlay_label.add_theme_color_override("font_color", Color(0.40, 0.90, 0.50))
	var timer := get_tree().create_timer(0.6)
	timer.timeout.connect(func():
		if p2p_overlay_layer != null:
			p2p_overlay_layer.queue_free()
			p2p_overlay_layer = null
		queue_redraw()
	)


# P2P対局の読み込み同期オーバーレイを作成する
func _create_p2p_overlay(initial_text: String) -> void:
	if p2p_overlay_layer != null:
		p2p_overlay_layer.queue_free()

	p2p_overlay_layer = CanvasLayer.new()
	p2p_overlay_layer.layer = 150
	add_child(p2p_overlay_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.88)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	p2p_overlay_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 180)
	center.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.18, 0.96)
	style.border_color = Color(0.84, 0.65, 0.30)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.text = "P2P通信対局"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(0.84, 0.65, 0.30))
	vbox.add_child(title_lbl)

	p2p_overlay_label = Label.new()
	p2p_overlay_label.text = initial_text
	p2p_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p2p_overlay_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p2p_overlay_label.add_theme_font_size_override("font_size", 16)
	vbox.add_child(p2p_overlay_label)


# 切断通知ダイアログを表示する
func _show_disconnect_dialog() -> void:
	if disconnect_dialog_layer != null:
		return

	# 読み込みオーバーレイがあれば消去する
	if p2p_overlay_layer != null:
		p2p_overlay_layer.queue_free()
		p2p_overlay_layer = null

	disconnect_dialog_layer = CanvasLayer.new()
	disconnect_dialog_layer.layer = 200
	add_child(disconnect_dialog_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.02, 0.04, 0.92)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	disconnect_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 220)
	center.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.14, 0.06, 0.08, 0.98)
	style.border_color = Color(0.95, 0.30, 0.30)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	panel.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.text = "通信が切断されました"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 22)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
	vbox.add_child(title_lbl)

	var msg_lbl := Label.new()
	msg_lbl.text = "対戦相手の通信が切断されたか、画面が閉じられました\n対局を終了します"
	msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_lbl.add_theme_font_size_override("font_size", 15)
	msg_lbl.add_theme_color_override("font_color", Color(0.90, 0.92, 0.96))
	vbox.add_child(msg_lbl)

	var exit_btn := Button.new()
	exit_btn.text = "タイトル画面に戻る"
	exit_btn.custom_minimum_size = Vector2(0, 46)
	exit_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	exit_btn.pressed.connect(_return_to_title)

	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.28, 0.12, 0.15)
	btn_style.border_color = Color(0.95, 0.40, 0.40)
	btn_style.set_border_width_all(1)
	btn_style.set_corner_radius_all(6)
	exit_btn.add_theme_stylebox_override("normal", btn_style)
	vbox.add_child(exit_btn)


# 一時切断時の再接続待機オーバーレイを表示する
func _show_reconnect_overlay(remaining_time: float) -> void:
	if reconnect_dialog_layer != null:
		return

	reconnect_dialog_layer = CanvasLayer.new()
	reconnect_dialog_layer.layer = 190
	add_child(reconnect_dialog_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.85)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	reconnect_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 200)
	center.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.10, 0.06, 0.98)
	style.border_color = Color(0.95, 0.70, 0.20)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.text = "通信が一時的に切断されました"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.80, 0.30))
	vbox.add_child(title_lbl)

	var msg_lbl := Label.new()
	msg_lbl.text = "対戦相手との通信が不安定になっています\n自動再接続を待機しています..."
	msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_lbl.add_theme_font_size_override("font_size", 14)
	msg_lbl.add_theme_color_override("font_color", Color(0.90, 0.92, 0.96))
	vbox.add_child(msg_lbl)

	reconnect_timer_label = Label.new()
	var sec: int = int(ceilf(maxf(remaining_time, 0.0)))
	reconnect_timer_label.text = "再接続待機中: 残り %d 秒" % sec
	reconnect_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reconnect_timer_label.add_theme_font_size_override("font_size", 16)
	reconnect_timer_label.add_theme_color_override("font_color", Color(1.0, 0.65, 0.25))
	vbox.add_child(reconnect_timer_label)

	reconnect_update_timer = Timer.new()
	reconnect_update_timer.wait_time = 0.25
	reconnect_update_timer.timeout.connect(func():
		if reconnect_timer_label != null and is_instance_valid(reconnect_timer_label):
			var cur_sec: int = int(ceilf(maxf(P2PNetwork.reconnect_timer, 0.0)))
			reconnect_timer_label.text = "再接続待機中: 残り %d 秒" % cur_sec
	)
	add_child(reconnect_update_timer)
	reconnect_update_timer.start()


# 再接続待機オーバーレイを非表示にしてリソースを解放する
func _hide_reconnect_overlay() -> void:
	if reconnect_update_timer != null:
		reconnect_update_timer.stop()
		reconnect_update_timer.queue_free()
		reconnect_update_timer = null
	reconnect_timer_label = null
	if reconnect_dialog_layer != null:
		reconnect_dialog_layer.queue_free()
		reconnect_dialog_layer = null



func _initialize_match_from_profiles(startup_players: Array) -> void:
	pieces.clear()
	hands = [[], []]
	decks = [[], []]
	promotion_decks = [[], []]
	graveyard.clear()
	public_notice = ""
	next_wall_id = 1
	pending_wall_square = Vector2i(-1, -1)
	selected_square = Vector2i(-1, -1)
	current_player = 0
	costs = [0, 0]
	reserves = [0, 0]
	turn_counts = [0, 0]
	selected_hand_index = -1
	has_summoned_soldier = [false, false]
	has_summoned_wall = [false, false]
	has_summoned_trap = [false, false]
	game_over = false
	winner = -1
	has_moved_this_turn = false
	discard_mode = false
	pending_discard_hand_number = 0
	game_initialized = false
	pending_special_trap_waiting_for_target = false
	pending_special_trap_effect = ""
	pending_special_trap_mode = ""
	pending_special_trap_square = Vector2i(-1, -1)
	pending_special_trap_owner = -1
	pending_special_trap_name = ""
	pending_special_trap_candidates.clear()
	pending_special_trap_automatic = false
	pending_special_trap_move_from = Vector2i(-1, -1)
	pending_special_trap_move_to = Vector2i(-1, -1)
	pending_special_trap_moving_piece.clear()
	pending_special_trap_triggered_traps.clear()
	pending_special_trap_next_index = 0
	battle_logs.clear()
	last_move_from = Vector2i(-1, -1)
	last_move_to = Vector2i(-1, -1)
	var sente_promotion_names: Array = startup_players[0]["promotion_deck"]
	var gote_promotion_names: Array = startup_players[1]["promotion_deck"]
	active_promotion_deck_names_by_player = [
		sente_promotion_names.duplicate(),
		gote_promotion_names.duplicate()
	]

	# 先手の王
	pieces[Vector2i(9, 5)] = {
		"category": "王",
		"name": "王",
		"movement_type": "king",
		"owner": 0,
		"original_owner": 0
	}

	# 後手の王
	pieces[Vector2i(1, 5)] = {
		"category": "王",
		"name": "王",
		"movement_type": "king",
		"owner": 1,
		"original_owner": 1
	}

	# 動作確認用の駒
	if USE_TEST_SETUP:
		# 捕獲テスト用の歩
		pieces[Vector2i(8, 5)] = {
			"category": "兵",
			"name": "歩",
			"movement_type": "pawn",
			"owner": 0
		}

		pieces[Vector2i(7, 5)] = {
			"category": "兵",
			"name": "歩",
			"movement_type": "pawn",
			"owner": 1
		}

		pieces[Vector2i(2, 4)] = {
			"category": "兵",
			"name": "歩",
			"movement_type": "pawn",
			"owner": 1
		}

		# 移動テスト用の仮配置
		pieces[Vector2i(7, 1)] = {
			"name": "香",
			"owner": 0
		}

		pieces[Vector2i(7, 3)] = {
			"name": "桂",
			"owner": 0
		}

		pieces[Vector2i(6, 5)] = {
			"name": "銀",
			"owner": 0
		}

		pieces[Vector2i(7, 7)] = {
			"name": "金",
			"owner": 0
		}

		pieces[Vector2i(5, 2)] = {
			"name": "角",
			"owner": 0
		}

		pieces[Vector2i(5, 8)] = {
			"name": "飛",
			"owner": 0
		}
	# P2P対局時は山札シャッフルの直前に乱数シードを確実に適用する
	if P2PNetwork.is_p2p_match and P2PNetwork.shared_random_seed != 0:
		seed(P2PNetwork.shared_random_seed)

	# 選択された各デッキから山札を作成する。
	for player in range(2):
		var player_profile: Dictionary = startup_players[player]
		for card_name in player_profile["main_deck"]:
			var card: Dictionary = CardDatabase.get_card(str(card_name))
			if card.is_empty():
				push_error("カードデータが見つかりません: " + str(card_name))
				continue
			card["name"] = str(card_name)
			card["owner"] = player
			card["original_owner"] = player
			card["is_captured"] = false
			decks[player].append(card)
		decks[player].shuffle()

	# 初期手札を3枚配る。
	for player in range(2):
		for i in range(3):
			draw_card(player)
	costs[0] = 1
	initialize_promotion_decks()
	initialize_promotion_dialog()
	game_initialized = true

	# CPU対局モードの場合はCPUインスタンスを生成する
	if is_cpu_match:
		cpu_player_instance = CPUPlayer.new(cpu_player_id, cpu_difficulty, self)
		print("CPU対局を開始した　難易度: %s, CPU陣営: %s" % [cpu_difficulty, "先手" if cpu_player_id == 0 else "後手"])
		if current_player == cpu_player_id:
			_trigger_cpu_turn_if_needed()

	queue_redraw()


func _get_card_texture(card_name: String) -> Texture2D:
	# 読み込み済みの画像を再利用する
	if card_texture_cache.has(card_name):
		var cached = card_texture_cache[card_name]
		if cached is Texture2D:
			return cached
		return null

	# カードデータに画像パスが指定されていれば優先する
	var card: Dictionary = CardDatabase.get_card(card_name)
	var candidates: Array[String] = []

	var specified_path := str(card.get("image_path", ""))
	if not specified_path.is_empty():
		candidates.append(specified_path)

	# 指定がない場合は、カード名と同じファイル名を探す
	for extension in ["jpg", "jpeg", "png", "webp"]:
		candidates.append(
			"res://assets/cards/%s.%s" % [card_name, extension]
		)

	# 存在する画像を読み込む
	for image_path in candidates:
		if not ResourceLoader.exists(image_path):
			continue

		var loaded_resource: Resource = load(image_path)

		if loaded_resource is Texture2D:
			var texture := loaded_resource as Texture2D
			card_texture_cache[card_name] = texture
			return texture

	# 見つからなかった場合も記録して、毎回探し直さない
	card_texture_cache[card_name] = null
	return null


func _draw_card_image(
	texture: Texture2D,
	target_rect: Rect2
) -> void:
	var image_size: Vector2 = texture.get_size()
	
	if image_size.x <= 0 or image_size.y <= 0:
		return
	
	var scale_factor: float = min(
		target_rect.size.x / image_size.x,
		target_rect.size.y / image_size.y
	)
	
	var drawn_size: Vector2 = image_size * scale_factor
	var drawn_position: Vector2 = target_rect.position + (
		target_rect.size - drawn_size
	) / 2.0
	
	draw_texture_rect(
		texture,
		Rect2(drawn_position, drawn_size),
		false
	)

func _create_title_return_button() -> void:
	# 描画より手前に表示するUIレイヤー
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	# ボタン本体
	var button := Button.new()
	button.text = "タイトルへ戻る"
	button.tooltip_text = "タイトル画面に戻ります"
	button.custom_minimum_size = Vector2(144, 40)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.add_theme_font_size_override("font_size", 14)

	# 画面左上に配置
	button.anchor_left = 0.0
	button.anchor_right = 0.0
	button.anchor_top = 0.0
	button.anchor_bottom = 0.0
	button.offset_left = 14.0
	button.offset_right = 158.0
	button.offset_top = 10.0
	button.offset_bottom = 50.0

	# ボタンの色
	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = Color(0.10, 0.13, 0.19)
	normal_style.border_color = Color(0.84, 0.65, 0.30)
	normal_style.set_border_width_all(1)
	normal_style.set_corner_radius_all(6)
	button.add_theme_stylebox_override("normal", normal_style)

	var hover_style := StyleBoxFlat.new()
	hover_style.bg_color = Color(0.16, 0.20, 0.28)
	hover_style.border_color = Color(1.0, 0.78, 0.40)
	hover_style.set_border_width_all(2)
	hover_style.set_corner_radius_all(6)
	button.add_theme_stylebox_override("hover", hover_style)

	button.add_theme_color_override(
		"font_color",
		Color(0.95, 0.96, 0.99)
	)

	ui_layer.add_child(button)
	button.pressed.connect(_return_to_title)

	# P2P対局時は「ルームへ戻る（再戦）」ボタンを下に配置する
	if P2PNetwork.is_p2p_match:
		var room_btn := Button.new()
		room_btn.text = "ルームへ戻る"
		room_btn.tooltip_text = "対戦準備ルームに戻ってデッキ変更や再戦を行う"
		room_btn.custom_minimum_size = Vector2(144, 38)
		room_btn.focus_mode = Control.FOCUS_NONE
		room_btn.mouse_filter = Control.MOUSE_FILTER_STOP
		room_btn.add_theme_font_size_override("font_size", 13)
		room_btn.anchor_left = 0.0
		room_btn.anchor_right = 0.0
		room_btn.anchor_top = 0.0
		room_btn.anchor_bottom = 0.0
		room_btn.offset_left = 14.0
		room_btn.offset_right = 158.0
		room_btn.offset_top = 54.0
		room_btn.offset_bottom = 92.0

		var r_style := StyleBoxFlat.new()
		r_style.bg_color = Color(0.18, 0.24, 0.35)
		r_style.border_color = Color(0.84, 0.65, 0.30)
		r_style.set_border_width_all(1)
		r_style.set_corner_radius_all(6)
		room_btn.add_theme_stylebox_override("normal", r_style)

		var r_hover := StyleBoxFlat.new()
		r_hover.bg_color = Color(0.24, 0.32, 0.46)
		r_hover.border_color = Color(1.0, 0.82, 0.45)
		r_hover.set_border_width_all(2)
		r_hover.set_corner_radius_all(6)
		room_btn.add_theme_stylebox_override("hover", r_hover)

		room_btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
		room_btn.pressed.connect(_return_to_room)
		ui_layer.add_child(room_btn)


# タッチ・マウス操作用のボタングループを生成する
func _create_action_ui_buttons() -> void:
	action_ui_layer = CanvasLayer.new()
	action_ui_layer.layer = 10
	add_child(action_ui_layer)

	# 1. 手番終了ボタン
	end_turn_button = Button.new()
	end_turn_button.text = "手番終了 (Space)"
	end_turn_button.tooltip_text = "手番を終了し、相手のターンへ移行する"
	end_turn_button.custom_minimum_size = Vector2(365, 46)
	end_turn_button.focus_mode = Control.FOCUS_NONE
	end_turn_button.add_theme_font_size_override("font_size", 16)
	end_turn_button.offset_left = 755.0
	end_turn_button.offset_top = 580.0
	end_turn_button.offset_right = 1120.0
	end_turn_button.offset_bottom = 626.0

	var end_turn_style := StyleBoxFlat.new()
	end_turn_style.bg_color = Color(0.12, 0.18, 0.28)
	end_turn_style.border_color = Color(0.84, 0.65, 0.30)
	end_turn_style.set_border_width_all(2)
	end_turn_style.set_corner_radius_all(6)
	end_turn_button.add_theme_stylebox_override("normal", end_turn_style)

	var end_turn_hover := StyleBoxFlat.new()
	end_turn_hover.bg_color = Color(0.18, 0.26, 0.40)
	end_turn_hover.border_color = Color(1.0, 0.82, 0.45)
	end_turn_hover.set_border_width_all(2)
	end_turn_hover.set_corner_radius_all(6)
	end_turn_button.add_theme_stylebox_override("hover", end_turn_hover)

	var end_turn_disabled := StyleBoxFlat.new()
	end_turn_disabled.bg_color = Color(0.10, 0.12, 0.16, 0.6)
	end_turn_disabled.border_color = Color(0.35, 0.38, 0.45, 0.5)
	end_turn_disabled.set_border_width_all(1)
	end_turn_disabled.set_corner_radius_all(6)
	end_turn_button.add_theme_stylebox_override("disabled", end_turn_disabled)

	end_turn_button.pressed.connect(_on_end_turn_button_pressed)
	action_ui_layer.add_child(end_turn_button)

	# 2. 選択解除ボタン
	cancel_button = Button.new()
	cancel_button.text = "選択解除 (Esc)"
	cancel_button.tooltip_text = "現在の選択や操作を取り消す"
	cancel_button.custom_minimum_size = Vector2(115, 40)
	cancel_button.focus_mode = Control.FOCUS_NONE
	cancel_button.add_theme_font_size_override("font_size", 14)
	cancel_button.offset_left = 1005.0
	cancel_button.offset_top = 530.0
	cancel_button.offset_right = 1120.0
	cancel_button.offset_bottom = 570.0

	var cancel_style := StyleBoxFlat.new()
	cancel_style.bg_color = Color(0.14, 0.16, 0.22)
	cancel_style.border_color = Color(0.40, 0.45, 0.55)
	cancel_style.set_border_width_all(1)
	cancel_style.set_corner_radius_all(6)
	cancel_button.add_theme_stylebox_override("normal", cancel_style)

	var cancel_hover := StyleBoxFlat.new()
	cancel_hover.bg_color = Color(0.20, 0.24, 0.32)
	cancel_hover.border_color = Color(0.60, 0.68, 0.80)
	cancel_hover.set_border_width_all(2)
	cancel_hover.set_corner_radius_all(6)
	cancel_button.add_theme_stylebox_override("hover", cancel_hover)

	var cancel_disabled := StyleBoxFlat.new()
	cancel_disabled.bg_color = Color(0.08, 0.10, 0.14, 0.4)
	cancel_disabled.border_color = Color(0.25, 0.28, 0.35, 0.3)
	cancel_disabled.set_border_width_all(1)
	cancel_disabled.set_corner_radius_all(6)
	cancel_button.add_theme_stylebox_override("disabled", cancel_disabled)

	cancel_button.pressed.connect(_on_cancel_button_pressed)
	action_ui_layer.add_child(cancel_button)

	# 3. 文脈アクションボタン（攻撃／罠起動）
	context_action_button = Button.new()
	context_action_button.text = "アクション"
	context_action_button.custom_minimum_size = Vector2(115, 40)
	context_action_button.focus_mode = Control.FOCUS_NONE
	context_action_button.add_theme_font_size_override("font_size", 14)
	context_action_button.offset_left = 880.0
	context_action_button.offset_top = 530.0
	context_action_button.offset_right = 995.0
	context_action_button.offset_bottom = 570.0
	context_action_button.visible = false

	context_action_button.pressed.connect(_on_action_button_pressed)
	action_ui_layer.add_child(context_action_button)

	# 4. 成デッキ確認ボタン
	promotion_deck_button = Button.new()
	promotion_deck_button.text = "成デッキ確認"
	promotion_deck_button.tooltip_text = "双方の成デッキの残りカードを確認する"
	promotion_deck_button.custom_minimum_size = Vector2(140, 46)
	promotion_deck_button.focus_mode = Control.FOCUS_NONE
	promotion_deck_button.add_theme_font_size_override("font_size", 14)
	promotion_deck_button.offset_left = 604.0
	promotion_deck_button.offset_top = 580.0
	promotion_deck_button.offset_right = 744.0
	promotion_deck_button.offset_bottom = 626.0

	var promo_btn_style := StyleBoxFlat.new()
	promo_btn_style.bg_color = Color(0.12, 0.16, 0.24)
	promo_btn_style.border_color = Color(0.70, 0.58, 0.32)
	promo_btn_style.set_border_width_all(1)
	promo_btn_style.set_corner_radius_all(6)
	promotion_deck_button.add_theme_stylebox_override("normal", promo_btn_style)

	var promo_btn_hover := StyleBoxFlat.new()
	promo_btn_hover.bg_color = Color(0.18, 0.24, 0.35)
	promo_btn_hover.border_color = Color(0.95, 0.80, 0.45)
	promo_btn_hover.set_border_width_all(2)
	promo_btn_hover.set_corner_radius_all(6)
	promotion_deck_button.add_theme_stylebox_override("hover", promo_btn_hover)

	promotion_deck_button.pressed.connect(_show_promotion_deck_dialog)
	action_ui_layer.add_child(promotion_deck_button)

	# 5. 操作ヘルプボタン（画面右上の「？」丸型ボタン）
	help_button = Button.new()
	help_button.text = "?"
	help_button.tooltip_text = "操作ヘルプ・ゲームルールを確認する"
	help_button.custom_minimum_size = Vector2(38, 38)
	help_button.focus_mode = Control.FOCUS_NONE
	help_button.add_theme_font_size_override("font_size", 18)
	help_button.offset_left = 1096.0
	help_button.offset_top = 12.0
	help_button.offset_right = 1134.0
	help_button.offset_bottom = 50.0

	var help_btn_style := StyleBoxFlat.new()
	help_btn_style.bg_color = Color(0.12, 0.16, 0.24)
	help_btn_style.border_color = Color(0.75, 0.65, 0.35)
	help_btn_style.set_border_width_all(2)
	help_btn_style.set_corner_radius_all(19)
	help_button.add_theme_stylebox_override("normal", help_btn_style)

	var help_btn_hover := StyleBoxFlat.new()
	help_btn_hover.bg_color = Color(0.19, 0.25, 0.38)
	help_btn_hover.border_color = Color(1.0, 0.88, 0.45)
	help_btn_hover.set_border_width_all(2)
	help_btn_hover.set_corner_radius_all(19)
	help_button.add_theme_stylebox_override("hover", help_btn_hover)

	help_button.pressed.connect(_show_help_dialog)
	action_ui_layer.add_child(help_button)

	# 6. 対局ログパネルのクリックボタン（全履歴モーダルを開く）
	battle_log_button = Button.new()
	battle_log_button.custom_minimum_size = Vector2(260, 72)
	battle_log_button.focus_mode = Control.FOCUS_NONE
	battle_log_button.tooltip_text = "クリックして対局ログ全履歴を表示する"
	battle_log_button.offset_left = 604.0
	battle_log_button.offset_top = 496.0
	battle_log_button.offset_right = 864.0
	battle_log_button.offset_bottom = 568.0

	var log_btn_normal := StyleBoxEmpty.new()
	battle_log_button.add_theme_stylebox_override("normal", log_btn_normal)

	var log_btn_hover := StyleBoxFlat.new()
	log_btn_hover.bg_color = Color(0.35, 0.45, 0.65, 0.12)
	log_btn_hover.border_color = Color(0.85, 0.70, 0.35, 0.75)
	log_btn_hover.set_border_width_all(2)
	log_btn_hover.set_corner_radius_all(4)
	battle_log_button.add_theme_stylebox_override("hover", log_btn_hover)

	battle_log_button.pressed.connect(_show_battle_log_dialog)
	action_ui_layer.add_child(battle_log_button)


# 成デッキ確認モーダルダイアログを表示する
func _show_promotion_deck_dialog() -> void:
	if promotion_deck_dialog_layer != null:
		return

	promotion_deck_dialog_layer = CanvasLayer.new()
	promotion_deck_dialog_layer.layer = 180
	add_child(promotion_deck_dialog_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.82)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			_hide_promotion_deck_dialog()
	)
	promotion_deck_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 360)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.12, 0.18, 0.98)
	style.border_color = Color(0.84, 0.68, 0.35)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "成デッキ状況"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.95, 0.80, 0.45))
	vbox.add_child(title)

	var local_player: int = P2PNetwork.local_player_id if P2PNetwork.is_p2p_match else human_player_id
	var opp_player: int = 1 - local_player

	# あなたの成デッキ
	var my_box := VBoxContainer.new()
	my_box.add_theme_constant_override("separation", 6)
	vbox.add_child(my_box)

	var my_title := Label.new()
	var my_cards: Array = promotion_decks[local_player]
	my_title.text = "【あなたの成デッキ（残り %d 枚）】" % my_cards.size()
	my_title.add_theme_font_size_override("font_size", 15)
	my_title.add_theme_color_override("font_color", Color(0.40, 0.85, 1.0))
	my_box.add_child(my_title)

	var my_names: Array[String] = []
	for c in my_cards:
		my_names.append(str(c.get("name", "?")))
	var my_content := Label.new()
	my_content.text = "、".join(my_names) if not my_names.is_empty() else "（成デッキの残りカードはありません）"
	my_content.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	my_content.custom_minimum_size.x = 460.0
	my_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	my_content.add_theme_font_size_override("font_size", 14)
	my_content.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	my_box.add_child(my_content)

	# 相手の成デッキ
	var opp_box := VBoxContainer.new()
	opp_box.add_theme_constant_override("separation", 6)
	vbox.add_child(opp_box)

	var opp_title := Label.new()
	var opp_cards: Array = promotion_decks[opp_player]
	opp_title.text = "【相手の成デッキ（残り %d 枚）】" % opp_cards.size()
	opp_title.add_theme_font_size_override("font_size", 15)
	opp_title.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45))
	opp_box.add_child(opp_title)

	var opp_names: Array[String] = []
	for c in opp_cards:
		opp_names.append(str(c.get("name", "?")))
	var opp_content := Label.new()
	opp_content.text = "、".join(opp_names) if not opp_names.is_empty() else "（成デッキの残りカードはありません）"
	opp_content.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	opp_content.custom_minimum_size.x = 460.0
	opp_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opp_content.add_theme_font_size_override("font_size", 14)
	opp_content.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	opp_box.add_child(opp_content)

	# 閉じるボタン
	var close_btn := Button.new()
	close_btn.text = "閉じる (Esc)"
	close_btn.custom_minimum_size = Vector2(160, 40)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_hide_promotion_deck_dialog)
	vbox.add_child(close_btn)


func _hide_promotion_deck_dialog() -> void:
	if promotion_deck_dialog_layer != null:
		promotion_deck_dialog_layer.queue_free()
		promotion_deck_dialog_layer = null


# 操作ヘルプモーダルダイアログを表示する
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
	panel.custom_minimum_size = Vector2(600, 480)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.12, 0.18, 0.98)
	style.border_color = Color(0.40, 0.70, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "操作方法・対戦ガイド"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.40, 0.85, 1.0))
	vbox.add_child(title)

	var sep := HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.25, 0.30, 0.40))
	vbox.add_child(sep)

	# 長文でもパネル幅に収まるようスクロールコンテナ内で折り返す
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var help_text := Label.new()
	help_text.text = """【基本操作】
・カード選択／召喚：手札をクリックして選択後、盤面の薄青マスをクリック
・駒の移動：自分の駒をクリックして選択後、移動可能マスをクリック
・手番終了：画面右下の「手番終了」ボタン または [Space] キー
・選択解除：画面右下の「選択解除」ボタン または [Esc] キー
・文脈アクション：弓手選択時の攻撃 [A] キー、特殊罠選択時の起動 [F] キー

【駒の捕獲とスリーブ（裏面）】
・相手の駒を捕獲すると、自分の手札に加わり再利用できます
・アナログTCG同様、相手の手札の裏面（スリーブ）を見ることで、奪われた自陣の駒が含まれているか確認できます（自陣スリーブ色のカードが相手の手札に表示されます）

【勝利条件】
・相手の「王」を捕獲するか、遠隔攻撃で討ち取ると勝利となります"""
	help_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	help_text.custom_minimum_size.x = 520.0
	help_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_text.add_theme_font_size_override("font_size", 13)
	help_text.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98))
	scroll.add_child(help_text)

	var close_btn := Button.new()
	close_btn.text = "閉じる (Esc)"
	close_btn.custom_minimum_size = Vector2(160, 40)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_hide_help_dialog)
	vbox.add_child(close_btn)


func _hide_help_dialog() -> void:
	if help_dialog_layer != null:
		help_dialog_layer.queue_free()
		help_dialog_layer = null


# 対局ログ全履歴モーダルダイアログを表示する
func _show_battle_log_dialog() -> void:
	if battle_log_dialog_layer != null:
		return

	battle_log_dialog_layer = CanvasLayer.new()
	battle_log_dialog_layer.layer = 180
	add_child(battle_log_dialog_layer)

	# 背景の暗転（クリックでダイアログを閉じる）
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.82)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			_hide_battle_log_dialog()
	)
	battle_log_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 480)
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

	# ヘッダー（タイトルと閉じるボタン）
	var header_hbox := HBoxContainer.new()
	vbox.add_child(header_hbox)

	var title_lbl := Label.new()
	title_lbl.text = "対局ログ全履歴（全 %d 件）" % battle_logs.size()
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hbox.add_child(title_lbl)

	var close_btn := Button.new()
	close_btn.text = "閉じる (Esc)"
	close_btn.custom_minimum_size = Vector2(100, 32)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.pressed.connect(_hide_battle_log_dialog)
	header_hbox.add_child(close_btn)

	var sep := HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.25, 0.30, 0.40))
	vbox.add_child(sep)

	# スクロールコンテナ
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(list_vbox)

	if battle_logs.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "まだ行動履歴はありません"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 14)
		empty_lbl.add_theme_color_override("font_color", Color(0.60, 0.65, 0.75))
		list_vbox.add_child(empty_lbl)
	else:
		for i in range(battle_logs.size()):
			var entry: Dictionary = battle_logs[i]
			var player_id: int = int(entry.get("player", 0))
			var log_text: String = str(entry.get("text", ""))

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)

			# ログ番号
			var num_lbl := Label.new()
			num_lbl.text = "#%02d" % (i + 1)
			num_lbl.custom_minimum_size.x = 35
			num_lbl.add_theme_font_size_override("font_size", 12)
			num_lbl.add_theme_color_override("font_color", Color(0.50, 0.55, 0.65))
			row.add_child(num_lbl)

			# 先手/後手バッジ
			var p_badge := Label.new()
			p_badge.text = "先手" if player_id == 0 else "後手"
			p_badge.custom_minimum_size.x = 42
			p_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			p_badge.add_theme_font_size_override("font_size", 12)
			var p_color := Color(0.40, 0.72, 1.0) if player_id == 0 else Color(1.0, 0.48, 0.45)
			p_badge.add_theme_color_override("font_color", p_color)
			row.add_child(p_badge)

			# 行動内容テキスト
			var text_lbl := Label.new()
			text_lbl.text = log_text
			text_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text_lbl.add_theme_font_size_override("font_size", 13)
			text_lbl.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98))
			row.add_child(text_lbl)

			list_vbox.add_child(row)

	# 一番下にスクロールする
	await get_tree().process_frame
	if is_instance_valid(scroll):
		var v_bar := scroll.get_v_scroll_bar()
		if v_bar != null:
			scroll.scroll_vertical = int(v_bar.max_value)


# 対局ログ全履歴モーダルダイアログを閉じる
func _hide_battle_log_dialog() -> void:
	if battle_log_dialog_layer != null:
		battle_log_dialog_layer.queue_free()
		battle_log_dialog_layer = null


func _on_end_turn_button_pressed() -> void:
	if game_over or discard_mode:
		return
	if is_cpu_match and current_player == cpu_player_id:
		return
	print("%sが手番を終了しました" % ("先手" if current_player == 0 else "後手"))
	_add_battle_log("手番を終了した", current_player)
	end_turn()


# 対局操作ログに行動履歴を追加する
func _add_battle_log(text: String, player: int = -1) -> void:
	var p: int = current_player if player == -1 else player
	battle_logs.append({
		"player": p,
		"text": text,
		"turn": turn_counts[0] + turn_counts[1] + 1
	})
	if battle_logs.size() > 40:
		battle_logs.remove_at(0)
	queue_redraw()


func _on_cancel_button_pressed() -> void:
	if pending_special_trap_waiting_for_target:
		# 罠の所有者のみが見送りを許可される（被害者側のキャンセルによる無効化を防止する）
		var can_cancel := false
		if is_cpu_match and pending_special_trap_owner == human_player_id:
			can_cancel = true
		elif P2PNetwork.is_p2p_match and pending_special_trap_owner == P2PNetwork.local_player_id:
			can_cancel = true
		elif not is_cpu_match and not P2PNetwork.is_p2p_match and pending_special_trap_owner == current_player:
			can_cancel = true

		if can_cancel:
			_finish_pending_special_trap(Vector2i(-1, -1))
		return

	var had_selection: bool = (
		selected_hand_index >= 0
		or selected_square.x != -1
		or pending_wall_square.x != -1
	)
	selected_hand_index = -1
	selected_square = Vector2i(-1, -1)
	pending_wall_square = Vector2i(-1, -1)
	pending_discard_hand_number = 0
	if had_selection:
		print("選択をキャンセルしました")
	queue_redraw()


func _on_action_button_pressed() -> void:
	if game_over or has_moved_this_turn:
		return
	if is_cpu_match and current_player == cpu_player_id:
		return
	if selected_square.x < 1 or not pieces.has(selected_square):
		return

	var selected_piece: Dictionary = pieces[selected_square]
	if AttackRules.is_archer(selected_piece):
		_perform_archer_attack()
	elif str(selected_piece.get("category", "")) == "罠" and TrapRules.is_special_effect(TrapRules.get_effect_id(selected_piece)):
		_activate_selected_special_trap()


# ボタンUIの活性状態および表示内容を最新のゲーム状態と同期する
func _update_action_ui() -> void:
	if action_ui_layer == null or end_turn_button == null or cancel_button == null or context_action_button == null:
		return

	# デッキ選択中・陣営選択中またはゲーム未初期化時は非表示とする
	var is_in_setup := (
		(deck_selection_layer != null and is_instance_valid(deck_selection_layer))
		or (side_selection_layer != null and is_instance_valid(side_selection_layer))
		or not game_initialized
	)
	action_ui_layer.visible = not is_in_setup
	if is_in_setup:
		return

	# P2P対局時、通信切断または相手の手番中は操作ボタンを制御する
	if P2PNetwork.is_p2p_match:
		if _p2p_disconnected:
			end_turn_button.disabled = true
			end_turn_button.text = "通信切断"
			cancel_button.disabled = true
			context_action_button.visible = false
			return
		elif reconnect_dialog_layer != null:
			end_turn_button.disabled = true
			end_turn_button.text = "再接続待機中..."
			cancel_button.disabled = true
			context_action_button.visible = false
			return
		elif current_player != P2PNetwork.local_player_id and pending_special_trap_mode == "":
			end_turn_button.disabled = true
			end_turn_button.text = "相手の手番（思考中...）"
			cancel_button.disabled = true
			context_action_button.visible = false
			return

	# CPU対局時、CPUの手番中は操作ボタンを無効化する
	if is_cpu_match and current_player == cpu_player_id:
		end_turn_button.disabled = true
		end_turn_button.text = "CPU思考中..."
		cancel_button.disabled = true
		context_action_button.visible = false
		return

	# 手番終了ボタンの更新
	if game_over:
		end_turn_button.disabled = true
		end_turn_button.text = "対局終了"
	elif discard_mode:
		end_turn_button.disabled = true
		end_turn_button.text = "手札超過：破棄中"
	else:
		end_turn_button.disabled = false
		end_turn_button.text = "手番終了 (Space)"

	# 選択解除ボタンの更新
	var has_selection: bool = (
		selected_hand_index >= 0
		or selected_square.x >= 1
		or pending_wall_square.x >= 1
		or pending_special_trap_waiting_for_target
	)
	cancel_button.disabled = not has_selection or game_over

	# 文脈アクションボタン（攻撃／罠起動）の更新
	if game_over or selected_square.x < 1 or not pieces.has(selected_square):
		context_action_button.visible = false
		return

	var selected_piece: Dictionary = pieces[selected_square]
	var piece_owner: int = int(selected_piece.get("owner", -1))
	if piece_owner != current_player:
		context_action_button.visible = false
		return

	if AttackRules.is_archer(selected_piece):
		context_action_button.visible = true
		var attack_target := _get_archer_attack_target_square(selected_square)
		var attack_cost := int(selected_piece.get("attack_cost", 1))
		var can_attack := attack_target.x >= 1 and not has_moved_this_turn and (costs[current_player] + reserves[current_player] >= attack_cost)
		context_action_button.text = "弓手 攻撃 (A)"
		context_action_button.disabled = not can_attack

		var attack_style := StyleBoxFlat.new()
		attack_style.bg_color = Color(0.38, 0.10, 0.12) if can_attack else Color(0.16, 0.10, 0.12, 0.5)
		attack_style.border_color = Color(0.95, 0.25, 0.25) if can_attack else Color(0.40, 0.25, 0.25, 0.5)
		attack_style.set_border_width_all(2)
		attack_style.set_corner_radius_all(6)
		context_action_button.add_theme_stylebox_override("normal", attack_style)
	elif str(selected_piece.get("category", "")) == "罠" and TrapRules.is_special_effect(TrapRules.get_effect_id(selected_piece)):
		context_action_button.visible = true
		var activation_cost := int(selected_piece.get("activation_cost", 1))
		var can_activate := not has_moved_this_turn and (costs[current_player] + reserves[current_player] >= activation_cost)
		context_action_button.text = "罠 起動 (F)"
		context_action_button.disabled = not can_activate

		var trap_style := StyleBoxFlat.new()
		trap_style.bg_color = Color(0.32, 0.20, 0.08) if can_activate else Color(0.16, 0.12, 0.08, 0.5)
		trap_style.border_color = Color(0.95, 0.65, 0.15) if can_activate else Color(0.40, 0.32, 0.15, 0.5)
		trap_style.set_border_width_all(2)
		trap_style.set_corner_radius_all(6)
		context_action_button.add_theme_stylebox_override("normal", trap_style)
	else:
		context_action_button.visible = false


func _return_to_title() -> void:
	_hide_reconnect_overlay()
	if P2PNetwork.is_p2p_match:
		P2PNetwork.close_connection()

	var title_path := "res://scenes/TitleScreen.tscn"

	if not ResourceLoader.exists(title_path):
		push_error(
			"タイトル画面が見つかりません: " + title_path
		)
		return

	var error := get_tree().change_scene_to_file(title_path)

	if error != OK:
		push_error(
			"タイトル画面への移動に失敗しました エラーコード: "
			+ str(error)
		)


# 対戦準備ルームへ戻る（P2P接続を維持したまま再戦準備を行う）
func _return_to_room() -> void:
	if P2PNetwork.is_p2p_match and P2PNetwork.is_connected_peer:
		P2PNetwork.send_message({"action": "return_to_room"})
	P2PNetwork.is_p2p_match = false
	var lobby_path := "res://scenes/P2PRoomLobby.tscn"
	get_tree().change_scene_to_file(lobby_path)


# 終局時の結果ダイアログを表示する
func _show_game_over_dialog() -> void:
	if game_over_dialog_layer != null:
		return

	game_over_dialog_layer = CanvasLayer.new()
	game_over_dialog_layer.layer = 120
	add_child(game_over_dialog_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.85)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	game_over_dialog_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 260)
	center.add_child(panel)

	var is_win: bool = false
	if P2PNetwork.is_p2p_match:
		is_win = (winner == P2PNetwork.local_player_id)
	elif is_cpu_match:
		is_win = (winner == human_player_id)
	else:
		is_win = (winner == 0)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.18, 0.98)
	style.border_color = Color(0.84, 0.65, 0.30) if is_win else Color(0.40, 0.45, 0.55)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	panel.add_child(vbox)

	var win_title := Label.new()
	win_title.text = "対局終了"
	win_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	win_title.add_theme_font_size_override("font_size", 24)
	win_title.add_theme_color_override("font_color", Color(0.84, 0.65, 0.30))
	vbox.add_child(win_title)

	var result_lbl := Label.new()
	if P2PNetwork.is_p2p_match or is_cpu_match:
		result_lbl.text = "あなたの勝利！" if is_win else "あなたの敗北..."
		result_lbl.add_theme_color_override("font_color", Color(0.40, 0.90, 0.50) if is_win else Color(1.0, 0.40, 0.40))
	else:
		result_lbl.text = "%sの勝利！" % ("先手" if winner == 0 else "後手")
		result_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	result_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_lbl.add_theme_font_size_override("font_size", 20)
	vbox.add_child(result_lbl)

	# P2P対局時は「対戦準備ルームに戻る（再戦）」ボタン
	if P2PNetwork.is_p2p_match:
		var rematch_btn := Button.new()
		rematch_btn.text = "対戦準備ルームに戻る (再戦)"
		rematch_btn.custom_minimum_size = Vector2(0, 48)
		rematch_btn.mouse_filter = Control.MOUSE_FILTER_STOP
		rematch_btn.add_theme_font_size_override("font_size", 16)

		var r_style := StyleBoxFlat.new()
		r_style.bg_color = Color(0.18, 0.26, 0.40)
		r_style.border_color = Color(0.84, 0.65, 0.30)
		r_style.set_border_width_all(2)
		r_style.set_corner_radius_all(6)
		rematch_btn.add_theme_stylebox_override("normal", r_style)
		rematch_btn.pressed.connect(_return_to_room)
		vbox.add_child(rematch_btn)

	var exit_btn := Button.new()
	exit_btn.text = "タイトル画面に戻る"
	exit_btn.custom_minimum_size = Vector2(0, 44)
	exit_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	exit_btn.add_theme_font_size_override("font_size", 15)
	exit_btn.pressed.connect(_return_to_title)
	vbox.add_child(exit_btn)


# 陣地の色は手番にかかわらず固定する。
# 先手の自陣（段七～九）は薄い青、後手の自陣（段一～三）は薄い赤。
func _territory_tint_for_square(square: Vector2i) -> Color:
	if square.x >= 7:
		return Color(0.22, 0.48, 1.0, 0.17)
	if square.x <= 3:
		return Color(1.0, 0.25, 0.30, 0.17)
	return Color(0.0, 0.0, 0.0, 0.0)


# 領地マス（2五・8五）を視覚的に示す。
func _draw_territory_markers() -> void:
	var territory_squares: Array[Vector2i] = [
		Vector2i(5, 2),
		Vector2i(5, 8)
	]
	var fill_color := Color(0.94, 0.70, 0.20, 0.20)
	var edge_color := Color(0.68, 0.40, 0.08, 0.90)

	for territory_square in territory_squares:
		var territory_rect: Rect2 = square_rect(territory_square)
		draw_rect(territory_rect, fill_color, true)
		draw_rect(territory_rect, edge_color, false, 2.0)

		# 駒が置かれても判別できるよう、印はマスの右上隅に置く。
		var marker_center: Vector2 = territory_rect.position + Vector2(CELL_SIZE - 10.0, 10.0)
		draw_arc(
			marker_center,
			4.5,
			0.0,
			TAU,
			20,
			edge_color,
			1.8
		)


# 選択中の駒について、実際の移動判定を使って合法候補を集める。
func _get_movement_highlight_squares() -> Array[Vector2i]:
	var result: Array[Vector2i] = []

	if game_over or has_moved_this_turn:
		return result
	if selected_square.x < 1 or not pieces.has(selected_square):
		return result

	var moving_piece: Dictionary = pieces[selected_square]
	if int(moving_piece.get("owner", -1)) != current_player:
		return result
	if str(moving_piece.get("category", "")) == "壁":
		return result

	for rank in range(1, BOARD_SIZE + 1):
		for file_number in range(1, BOARD_SIZE + 1):
			var target_square := Vector2i(rank, file_number)
			if can_move(selected_square, target_square):
				result.append(target_square)

	return result


# 同じ筋に自分の未成の歩があるか確認（二歩防止）。
func _has_unpromoted_pawn_on_file(player: int, file_number: int) -> bool:
	for existing_square in pieces:
		var existing_piece: Dictionary = pieces[existing_square]
		if int(existing_piece.get("owner", -1)) != player:
			continue
		if str(existing_piece.get("category", "")) != "兵":
			continue
		if str(existing_piece.get("name", "")) != "歩":
			continue
		if existing_square.y == file_number:
			return true
	return false


# 選択カードについて、召喚処理と同じルールで配置可能マスを集める。
# 領地マスかどうか（座標は Vector2i(段, 筋)）
func _is_territory_square(square: Vector2i) -> bool:
	return square == Vector2i(5, 2) or square == Vector2i(5, 8)


# 領地への兵の召喚は、召喚制限ラインがその段まで到達している場合のみ許可する。
# 先手は小さい段番号ほど前進、後手は大きい段番号ほど前進。
# 最前線と同じ段も「ライン内」として扱う。
func _territory_is_within_summon_line(square: Vector2i, player: int) -> bool:
	return SummonRules.is_in_summon_range(pieces, square, player)

func _get_summon_highlight_squares() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if game_over or discard_mode:
		return result
	if selected_hand_index < 0 or selected_hand_index >= hands[current_player].size():
		return result

	var selected_card: Dictionary = hands[current_player][selected_hand_index]
	if not is_summonable_piece(selected_card):
		return result

	var category: String = str(selected_card.get("category", ""))
	var card_name: String = str(selected_card.get("name", ""))
	var needed_cost: int = int(selected_card.get("cost", 0))
	if costs[current_player] + reserves[current_player] < needed_cost:
		return result

	match category:
		"兵":
			if has_summoned_soldier[current_player]:
				return result
		"壁":
			if has_summoned_wall[current_player]:
				return result
		"罠":
			if has_summoned_trap[current_player]:
				return result
		_:
			return result

	var wall_length: int = int(selected_card.get("wall_length", 1))
	if category == "壁" and wall_length == 2 and pending_wall_square.x >= 1:
		if not WallRules.is_valid_wall_square(pieces, pending_wall_square, current_player):
			return result

	for rank in range(1, BOARD_SIZE + 1):
		for file_number in range(1, BOARD_SIZE + 1):
			var target_square := Vector2i(rank, file_number)
			if pieces.has(target_square):
				continue

			# 領地は常時召喚可能ではない。兵だけ、召喚制限ライン到達後に候補とする。
			if category == "兵" and _is_territory_square(target_square):
				if not _territory_is_within_summon_line(target_square, current_player):
					continue

			if category == "壁":
				if wall_length == 2 and pending_wall_square.x >= 1:
					var distance: int = absi(target_square.x - pending_wall_square.x) + absi(target_square.y - pending_wall_square.y)
					if distance != 1:
						continue
				if not WallRules.is_valid_wall_square(pieces, target_square, current_player):
					continue
			else:
				var placement_error: String = SummonRules.get_non_wall_placement_error(
					pieces,
					target_square,
					current_player,
					category
				)
				if placement_error != "":
					continue
				if category == "兵" and card_name == "歩":
					if _has_unpromoted_pawn_on_file(current_player, target_square.y):
						continue

			result.append(target_square)

	return result


# 召喚可能マスを薄い緑色で強調する。
func _draw_summon_highlights() -> void:
	for target_square in _get_summon_highlight_squares():
		var target_rect: Rect2 = square_rect(target_square)
		draw_rect(target_rect, Color(0.18, 0.78, 0.34, 0.23), true)
		draw_rect(target_rect, Color(0.12, 0.58, 0.24, 0.78), false, 1.5)


# 移動先は赤い点、駒を捕獲できるマスは赤い輪で示す。
func _draw_movement_highlights() -> void:
	for target_square in _get_movement_highlight_squares():
		var target_center: Vector2 = square_rect(target_square).get_center()
		if pieces.has(target_square):
			draw_arc(
				target_center,
				12.0,
				0.0,
				TAU,
				24,
				Color(0.92, 0.10, 0.14, 0.95),
				2.5
			)
		else:
			draw_circle(target_center, 4.0, Color(0.92, 0.10, 0.14, 0.88))

# 選択中の弓手または成弓が、正面2マス先の敵駒を攻撃できる場合に表示する。
func _get_archer_attack_target_square(archer_square: Vector2i) -> Vector2i:
	if game_over or has_moved_this_turn or not pieces.has(archer_square):
		return Vector2i(-1, -1)
	var archer: Dictionary = pieces[archer_square]
	var attack_cost := int(archer.get("attack_cost", 1))
	if costs[current_player] + reserves[current_player] < attack_cost:
		return Vector2i(-1, -1)
	return AttackRules.get_archer_target_square(
		pieces,
		archer_square,
		current_player,
		BOARD_SIZE
	)

func _draw_archer_attack_highlight() -> void:
	if selected_square.x < 1:
		return
	var target_square := _get_archer_attack_target_square(selected_square)
	if target_square.x < 1:
		return
	var target_rect := square_rect(target_square)
	draw_rect(target_rect, Color(1.0, 0.18, 0.10, 0.20), true)
	draw_rect(target_rect, Color(1.0, 0.20, 0.12, 0.95), false, 3.0)



# 駒の表示名を、盤上で読みやすい正式名称に変換する。
func _get_piece_display_label(piece: Dictionary) -> String:
	var piece_name: String = str(piece.get("name", "?"))
	match piece_name:
		"歩":
			return "歩兵"
		"香":
			return "香車"
		"桂":
			return "桂馬"
		"銀":
			return "銀将"
		"金":
			return "金将"
		"角":
			return "角行"
		"飛":
			return "飛車"
		"王":
			return "王将"
		"馬":
			return "龍馬"
		"龍":
			return "龍王"
		_:
			return piece_name


# 将棋の駒形を描画する　手前のプレイヤーの駒は画面上向き、奥のプレイヤーの駒は画面下向きに尖らせる
func _draw_shogi_piece(center: Vector2, piece_owner: int, border_color: Color, label: String) -> void:
	var bottom_player: int = 1 if _is_board_rotated() else 0
	var forward_sign: float = -1.0 if piece_owner == bottom_player else 1.0
	# 本物の将棋駒のプロポーション（底辺が最も広く、上部に向かってすぼまり屋根型に尖る五角形）
	var points := PackedVector2Array([
		center + Vector2(0.0, 22.0 * forward_sign),
		center + Vector2(16.0, 11.0 * forward_sign),
		center + Vector2(19.0, -20.0 * forward_sign),
		center + Vector2(-19.0, -20.0 * forward_sign),
		center + Vector2(-16.0, 11.0 * forward_sign)
	])
	var fill_color: Color = Color(0.91, 0.84, 0.68)
	if piece_owner == 1:
		fill_color = Color(0.92, 0.78, 0.73)
	draw_colored_polygon(points, fill_color)

	var outline_points := PackedVector2Array()
	for point in points:
		outline_points.append(point)
	outline_points.append(points[0])
	draw_polyline(outline_points, border_color, 2.5, true)

	# 文字は両陣営とも読みやすい向きのまま中央に表示する
	var text_y_offset: float = 3.0 - (2.0 * forward_sign)
	draw_string(
		JP_FONT,
		Vector2(center.x - 20.0, center.y + text_y_offset),
		label,
		HORIZONTAL_ALIGNMENT_CENTER,
		40.0,
		14,
		Color(0.14, 0.11, 0.08)
	)


func _draw() -> void:
	# 背景を濃い紺色にする
	draw_rect(
		Rect2(Vector2.ZERO, get_viewport_rect().size),
		Color(0.075, 0.09, 0.14),
		true
	)

	# ZONE 1: 手番・王手・山札・手札情報（X: 180 〜 365）
	var status: String = (
		"先手の手番" if current_player == 0 else "後手の手番"
	)
	var status_color: Color = Color(0.40, 0.75, 1.0) if current_player == 0 else Color(1.0, 0.48, 0.45)

	if game_over:
		status = "先手の勝利！" if winner == 0 else "後手の勝利！"
		status_color = Color(1.0, 0.85, 0.30)
		_show_game_over_dialog()

	draw_string(
		JP_FONT,
		Vector2(180, 32),
		status,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22,
		status_color
	)

	# 王手表示
	var is_in_check: bool = not game_over and CheckRules.is_in_check(pieces, current_player)
	if is_in_check:
		draw_string(
			JP_FONT,
			Vector2(180, 56),
			"【王手！】",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			20,
			Color(1.0, 0.28, 0.28)
		)

	# 山札・手札枚数情報（筋番号 Y=118 より十分に上の領域に収める）
	var info_y := 56.0 if not is_in_check else 78.0
	draw_string(
		JP_FONT,
		Vector2(180, info_y),
		"山札: 先手%d枚 / 後手%d枚" % [decks[0].size(), decks[1].size()],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		13,
		Color(0.80, 0.84, 0.92)
	)
	if not is_in_check:
		draw_string(
			JP_FONT,
			Vector2(180, info_y + 18.0),
			"手札: 先手%d枚 / 後手%d枚" % [hands[0].size(), hands[1].size()],
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			13,
			Color(0.80, 0.84, 0.92)
		)

	# ZONE 2: コスト＆備蓄HUDパネル（X: 375 〜 725、幅 350px、高さ 92px）
	# コストと備蓄を特大フォントで強調し、ひと目で把握できるようにする
	var cost_panel_rect := Rect2(Vector2(375, 10), Vector2(350, 92))
	draw_rect(cost_panel_rect, Color(0.08, 0.11, 0.17, 0.88), true)
	draw_rect(cost_panel_rect, Color(0.30, 0.38, 0.50, 0.75), false, 1.2)

	# 中央の区切り線
	draw_line(Vector2(385, 56), Vector2(715, 56), Color(0.25, 0.30, 0.42, 0.6), 1.0)

	var font := JP_FONT
	var label_size := 13
	var cost_num_size := 26
	var rec_size := 13
	var reserve_num_size := 18

	# 先手情報（上段 Y: 40）
	var sente_rec := _calculate_expected_recovery(0)
	var sente_nick := ""
	if P2PNetwork.is_p2p_match:
		var s_name := P2PNetwork.local_nickname if P2PNetwork.local_player_id == 0 else P2PNetwork.remote_nickname
		sente_nick = "[あなた]" if P2PNetwork.local_player_id == 0 else "[%s]" % s_name
	elif is_cpu_match:
		var diff_kanji := "初級" if cpu_difficulty == "easy" else ("中級" if cpu_difficulty == "normal" else "最強")
		sente_nick = "[あなた]" if human_player_id == 0 else "[CPU(%s)]" % diff_kanji

	var s_x := 387.0
	var s_y := 40.0
	var s_name_text := "先手%s " % sente_nick
	var s_col := Color(0.40, 0.75, 1.0) if current_player == 0 else Color(0.70, 0.78, 0.88)
	draw_string(font, Vector2(s_x, s_y - 4.0), s_name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, s_col)
	s_x += font.get_string_size(s_name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x

	var cost_title_text := "コスト "
	draw_string(font, Vector2(s_x, s_y - 4.0), cost_title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Color(0.85, 0.88, 0.95))
	s_x += font.get_string_size(cost_title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x

	# コスト数値（特大太字）
	var s_cost_str := str(costs[0])
	var s_num_col := Color(0.35, 0.82, 1.0) if current_player == 0 else Color(0.75, 0.82, 0.92)
	draw_string(font, Vector2(s_x, s_y + 1.0), s_cost_str, HORIZONTAL_ALIGNMENT_LEFT, -1, cost_num_size, s_num_col)
	s_x += font.get_string_size(s_cost_str, HORIZONTAL_ALIGNMENT_LEFT, -1, cost_num_size).x

	# 次回復量
	var s_rec_str := " (+%d)  " % sente_rec
	draw_string(font, Vector2(s_x, s_y - 4.0), s_rec_str, HORIZONTAL_ALIGNMENT_LEFT, -1, rec_size, Color(0.45, 0.90, 0.55))
	s_x += font.get_string_size(s_rec_str, HORIZONTAL_ALIGNMENT_LEFT, -1, rec_size).x

	# 備蓄
	var res_title := "備蓄 "
	draw_string(font, Vector2(s_x, s_y - 4.0), res_title, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Color(0.85, 0.88, 0.95))
	s_x += font.get_string_size(res_title, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x

	var s_res_str := "%d/%d" % [reserves[0], MAX_RESERVES]
	draw_string(font, Vector2(s_x, s_y - 1.0), s_res_str, HORIZONTAL_ALIGNMENT_LEFT, -1, reserve_num_size, Color(0.95, 0.82, 0.35))
	s_x += font.get_string_size(s_res_str, HORIZONTAL_ALIGNMENT_LEFT, -1, reserve_num_size).x

	# 先手手番時の下線
	if current_player == 0 and not game_over:
		draw_line(Vector2(385, 50), Vector2(mini(int(s_x + 6), 715), 50), Color(0.35, 0.75, 1.0), 2.5)

	# 後手情報（下段 Y: 86）
	var gote_rec := _calculate_expected_recovery(1)
	var gote_nick := ""
	if P2PNetwork.is_p2p_match:
		var g_name := P2PNetwork.local_nickname if P2PNetwork.local_player_id == 1 else P2PNetwork.remote_nickname
		gote_nick = "[あなた]" if P2PNetwork.local_player_id == 1 else "[%s]" % g_name
	elif is_cpu_match:
		var diff_kanji := "初級" if cpu_difficulty == "easy" else ("中級" if cpu_difficulty == "normal" else "最強")
		gote_nick = "[あなた]" if human_player_id == 1 else "[CPU(%s)]" % diff_kanji

	var g_x := 387.0
	var g_y := 86.0
	var g_name_text := "後手%s " % gote_nick
	var g_col := Color(1.0, 0.48, 0.45) if current_player == 1 else Color(0.70, 0.78, 0.88)
	draw_string(font, Vector2(g_x, g_y - 4.0), g_name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, g_col)
	g_x += font.get_string_size(g_name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x

	var g_cost_title := "コスト "
	draw_string(font, Vector2(g_x, g_y - 4.0), g_cost_title, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Color(0.85, 0.88, 0.95))
	g_x += font.get_string_size(g_cost_title, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x

	# コスト数値（特大太字）
	var g_cost_str := str(costs[1])
	var g_num_col := Color(1.0, 0.48, 0.45) if current_player == 1 else Color(0.75, 0.82, 0.92)
	draw_string(font, Vector2(g_x, g_y + 1.0), g_cost_str, HORIZONTAL_ALIGNMENT_LEFT, -1, cost_num_size, g_num_col)
	g_x += font.get_string_size(g_cost_str, HORIZONTAL_ALIGNMENT_LEFT, -1, cost_num_size).x

	# 次回復量
	var g_rec_str := " (+%d)  " % gote_rec
	draw_string(font, Vector2(g_x, g_y - 4.0), g_rec_str, HORIZONTAL_ALIGNMENT_LEFT, -1, rec_size, Color(0.45, 0.90, 0.55))
	g_x += font.get_string_size(g_rec_str, HORIZONTAL_ALIGNMENT_LEFT, -1, rec_size).x

	# 備蓄
	draw_string(font, Vector2(g_x, g_y - 4.0), res_title, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Color(0.85, 0.88, 0.95))
	g_x += font.get_string_size(res_title, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x

	var g_res_str := "%d/%d" % [reserves[1], MAX_RESERVES]
	draw_string(font, Vector2(g_x, g_y - 1.0), g_res_str, HORIZONTAL_ALIGNMENT_LEFT, -1, reserve_num_size, Color(0.95, 0.82, 0.35))
	g_x += font.get_string_size(g_res_str, HORIZONTAL_ALIGNMENT_LEFT, -1, reserve_num_size).x

	# 後手手番時の下線
	if current_player == 1 and not game_over:
		draw_line(Vector2(385, 96), Vector2(mini(int(g_x + 6), 715), 96), Color(1.0, 0.48, 0.45), 2.5)

	# 旗本の公開情報など、両プレイヤーに見せる通知。
	if not public_notice.is_empty():
		draw_string(
			JP_FONT,
			Vector2(80, 116),
			public_notice,
			HORIZONTAL_ALIGNMENT_LEFT,
			680,
			15,
			Color(1.0, 0.86, 0.48)
		)

	# 盤面
	for row in range(BOARD_SIZE):
		for col in range(BOARD_SIZE):
			var rect := Rect2(
				BOARD_ORIGIN + Vector2(
					col * CELL_SIZE,
					row * CELL_SIZE
				),
				Vector2(CELL_SIZE, CELL_SIZE)
			)

			draw_rect(rect, Color(0.94, 0.90, 0.79), true)
			var logical_square: Vector2i = _screen_cell_to_square(row, col)
			var zone_tint: Color = _territory_tint_for_square(logical_square)
			if zone_tint.a > 0.0:
				draw_rect(rect, zone_tint, true)
			draw_rect(rect, Color(0.28, 0.31, 0.36), false, 1.0)

	# 領地（2五・8五）を明示する
	_draw_territory_markers()

	# 直前に駒が移動したマスをハイライト表示する
	_draw_last_move_highlights()

	# 筋の番号（盤面反転時は左右も反転する）
	var is_rotated := _is_board_rotated()
	for col in range(BOARD_SIZE):
		var file_text: String = str(col + 1) if is_rotated else str(BOARD_SIZE - col)
		draw_string(
			JP_FONT,
			BOARD_ORIGIN + Vector2(
				col * CELL_SIZE + 25,
				-12
			),
			file_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			18,
			Color(0.92, 0.94, 0.98)
		)

	# 段の番号（漢数字、盤面反転時は上下も反転する）
	for row in range(BOARD_SIZE):
		var rank_text: String = RANK_KANJI[BOARD_SIZE - 1 - row] if is_rotated else RANK_KANJI[row]
		draw_string(
			JP_FONT,
			BOARD_ORIGIN + Vector2(
				-25,
				row * CELL_SIZE + 36
			),
			rank_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			18,
			Color(0.92, 0.94, 0.98)
		)

	# 選択中のマス
	if selected_square.x >= 1:
		draw_rect(
			square_rect(selected_square),
			Color(0.20, 0.55, 1.0, 0.40),
			true
		)

	# 馬防柵の配置途中のマス
	if pending_wall_square.x >= 1:
		draw_rect(
			square_rect(pending_wall_square),
			Color(1.0, 0.60, 0.10, 0.50),
			true
		)

	# 選択したカードを配置できる空きマスを表示する。
	_draw_summon_highlights()

	# 駒　兵・王・成は将棋の駒形にし、尖った側を進行方向に向ける
	# 壁・罠は従来の円形表示を維持する
	for square in pieces:
		var piece: Dictionary = pieces[square]
		var center: Vector2 = square_rect(square).get_center()
		var category: String = str(piece.get("category", ""))
		var piece_name: String = str(piece.get("name", "?"))
		var piece_owner: int = int(piece.get("owner", -1))

		var is_hidden_trap: bool = (
			category == "罠"
			and bool(piece.get("is_face_down", false))
		)

		var piece_color: Color = Color(0.12, 0.32, 0.72)
		if piece_owner == 1:
			piece_color = Color(0.72, 0.18, 0.20)

		var display_name: String = _get_piece_display_label(piece)
		if is_hidden_trap:
			piece_color = Color(0.28, 0.30, 0.34)
			display_name = "伏"

		var is_shogi_piece: bool = (
			category in ["兵", "王", "成"]
			or piece_name in ["歩", "香", "桂", "銀", "金", "角", "飛", "王", "馬", "龍"]
		)

		if is_shogi_piece and not is_hidden_trap:
			_draw_shogi_piece(center, piece_owner, piece_color, display_name)
		else:
			draw_circle(center, 20.0, piece_color)
			draw_string(
				JP_FONT,
				center + Vector2(-12, 7),
				display_name,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				16,
				Color.WHITE
			)

	# 選択駒の移動可能マスを駒の上に重ねて表示する。
	_draw_movement_highlights()
	_draw_archer_attack_highlight()

	# 発動待ちの特殊罠が選択対象にできる敵駒を表示する。
	_draw_special_trap_target_highlights()

	# 現在表示するプレイヤーの手札を決定する（P2P対局時・CPU戦時は常に人間の手札）
	var display_player: int = current_player
	if P2PNetwork.is_p2p_match:
		display_player = P2PNetwork.local_player_id
	elif is_cpu_match:
		display_player = human_player_id
	var current_hand: Array = hands[display_player]

	var hand_title: String = ""
	var title_color: Color = Color(0.95, 0.97, 1.0)
	if P2PNetwork.is_p2p_match:
		if _p2p_disconnected:
			hand_title = "通信が切断されました　タイトルに戻ってください"
			title_color = Color(1.0, 0.35, 0.35)
		elif reconnect_dialog_layer != null:
			hand_title = "一時切断中　再接続を待機しています..."
			title_color = Color(1.0, 0.70, 0.20)
		elif current_player == P2PNetwork.local_player_id:
			if discard_mode:
				hand_title = "手札超過：破棄するカードをクリックしてください（%d枚）" % current_hand.size()
				title_color = Color(1.0, 0.45, 0.40)
			else:
				hand_title = "あなたの手札（%d/5） - あなたの手番" % current_hand.size()
				title_color = Color(0.45, 0.90, 0.55)
		else:
			hand_title = "あなたの手札（%d/5） - 相手の手番（思考中...）" % current_hand.size()
			title_color = Color(0.70, 0.73, 0.80)
	elif is_cpu_match:
		if current_player == human_player_id:
			if discard_mode:
				hand_title = "手札超過：破棄するカードをクリックしてください（%d枚）" % current_hand.size()
				title_color = Color(1.0, 0.45, 0.40)
			else:
				hand_title = "あなたの手札（%d/5） - あなたの手番" % current_hand.size()
				title_color = Color(0.45, 0.90, 0.55)
		else:
			hand_title = "あなたの手札（%d/5） - CPUの手番（思考中...）" % current_hand.size()
			title_color = Color(0.70, 0.73, 0.80)
	elif discard_mode:
		hand_title = "手札超過：破棄するカードをクリックしてください（%d枚）" % current_hand.size()
		title_color = Color(1.0, 0.45, 0.40)
	else:
		hand_title = "%sの手札（%d/5）" % [
			"先手" if current_player == 0 else "後手",
			current_hand.size()
		]

	# 相手の手札（枚数・裏面スリーブ）を描画する
	_draw_opponent_hand()

	draw_string(
		JP_FONT,
		Vector2(604, 135),
		hand_title,
		HORIZONTAL_ALIGNMENT_LEFT,
		540,
		18,
		title_color
	)

	if shared_test_mode and current_player != local_test_player:
		draw_string(
			JP_FONT,
			Vector2(604, 200),
			"（画面共有中：相手の手札は非表示）",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			16,
			Color(0.70, 0.73, 0.80)
		)
		draw_string(
			JP_FONT,
			Vector2(604, 230),
			"相手の行動をお待ちください。",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			14,
			Color(0.55, 0.58, 0.65)
		)
	else:
		if current_hand.is_empty():
			draw_string(
				JP_FONT,
				Vector2(614, 200),
				"手札がありません",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				18,
				Color(0.82, 0.86, 0.92)
			)

		# 手札をカード状に描画
		for hand_index in range(current_hand.size()):
			var card: Dictionary = current_hand[hand_index]
			var card_rect: Rect2 = hand_card_rect(hand_index)
	
			var is_selected: bool = (
				selected_hand_index == hand_index
			)
	
			# 選択状態に応じた枠線
			var border_color: Color = (
				Color(1.0, 0.68, 0.12)
				if is_selected
				else Color(0.34, 0.39, 0.48)
			)
	
			# カード画像を取得
			var card_name_for_texture: String = str(
				card.get("name", "")
			)
			var card_texture: Texture2D = _get_card_texture(
				card_name_for_texture
			)
	
			if card_texture != null:
				# 画像カード：背景を描いてから画像を重ねる
				draw_rect(
					card_rect,
					Color(0.96, 0.95, 0.88),
					true
				)
	

	
				_draw_card_image(
					card_texture,
					card_rect
				)
	
				# 選択状態の枠線は画像より後に描画
				draw_rect(
					card_rect,
					border_color,
					false,
					4.0 if is_selected else 2.0
				)

				# 捕獲した駒（元は相手の駒）には金色の奪取バッジを表示する
				_draw_captured_badge_if_needed(card, card_rect, display_player)

				# 画像カードでは、従来の文字描画をスキップ
				continue
	
			# 画像がない場合は、従来の文字カードを表示
			var card_background: Color = Color(0.96, 0.95, 0.88)
	
			if is_selected:
				card_background = Color(1.0, 0.95, 0.72)
	
			draw_rect(
				card_rect,
				card_background,
				true
			)
	
			draw_rect(
				card_rect,
				border_color,
				false,
				4.0 if is_selected else 2.0
			)
	
			# カテゴリーごとの色帯
			var category: String = str(
				card.get("category", "")
			)
	
			var category_color: Color = Color(0.16, 0.35, 0.72)
	
			if category == "壁":
				category_color = Color(0.48, 0.32, 0.18)
			elif category == "罠":
				category_color = Color(0.62, 0.20, 0.22)
	
			draw_rect(
				Rect2(
					card_rect.position,
					Vector2(HAND_CARD_SIZE.x, 7)
				),
				category_color,
				true
			)
	
			# カテゴリー
			draw_string(
				JP_FONT,
				card_rect.position + Vector2(9, 30),
				category,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				16,
				Color(0.27, 0.30, 0.36)
			)
	
			# カード名
			draw_string(
				JP_FONT,
				card_rect.position + Vector2(6, 72),
				card_name_for_texture,
				HORIZONTAL_ALIGNMENT_CENTER,
				HAND_CARD_SIZE.x - 12,
				22 if card_name_for_texture.length() <= 2 else 18,
				Color(0.09, 0.12, 0.18)
			)
	
			# コスト表示欄
			draw_rect(
				Rect2(
					card_rect.position + Vector2(
						HAND_CARD_SIZE.x - 40,
						12
					),
					Vector2(30, 25)
				),
				Color(0.12, 0.16, 0.23),
				true
			)
	
			draw_string(
				JP_FONT,
				card_rect.position + Vector2(
					HAND_CARD_SIZE.x - 35,
					30
				),
				str(card.get("cost", 0)),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				16,
				Color.WHITE
			)
	
			draw_string(
				JP_FONT,
				card_rect.position + Vector2(9, 118),
				"コスト: %d" % int(card.get("cost", 0)),
				HORIZONTAL_ALIGNMENT_LEFT,
				HAND_CARD_SIZE.x - 14,
				14,
				Color(0.27, 0.30, 0.36)
			)

			# 捕獲した駒（元は相手の駒）には金色の奪取バッジを表示する
			_draw_captured_badge_if_needed(card, card_rect, display_player)

	# 直近の対局操作ログパネルを描画する（成デッキや操作ガイドは下部ボタンから確認可能）
	_draw_battle_log_panel()

	_update_action_ui()


# 直前に駒が移動したマス（移動元・移動先）を薄い枠と塗りで明示する
func _draw_last_move_highlights() -> void:
	if last_move_from.x >= 1 and last_move_from.y >= 1:
		var from_rect := square_rect(last_move_from)
		draw_rect(from_rect, Color(0.95, 0.85, 0.35, 0.16), true)
		draw_rect(from_rect, Color(0.95, 0.85, 0.35, 0.50), false, 2.0)
	if last_move_to.x >= 1 and last_move_to.y >= 1:
		var to_rect := square_rect(last_move_to)
		draw_rect(to_rect, Color(0.95, 0.85, 0.35, 0.28), true)
		draw_rect(to_rect, Color(1.0, 0.90, 0.40, 0.80), false, 2.5)


# 相手の手札枚数と裏面カード（スリーブ）を描画する（ZONE 3: 画面右上）
func _draw_opponent_hand() -> void:
	var local_player: int = current_player
	if P2PNetwork.is_p2p_match:
		local_player = P2PNetwork.local_player_id
	elif is_cpu_match:
		local_player = human_player_id
	var opp_player: int = 1 - local_player
	var opp_hand: Array = hands[opp_player]

	# 相手の手札ラベル
	var opp_label := "相手の手札"
	if is_cpu_match:
		opp_label = "CPUの手札"
	elif P2PNetwork.is_p2p_match:
		var opp_name := P2PNetwork.remote_nickname if P2PNetwork.remote_nickname != "" else "相手"
		opp_label = "%sの手札" % opp_name
	else:
		opp_label = "後手の手札" if local_player == 0 else "先手の手札"

	var title_text := "%s（%d/5枚）" % [opp_label, opp_hand.size()]
	draw_string(
		JP_FONT,
		Vector2(745, 26),
		title_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		14,
		Color(0.85, 0.88, 0.95)
	)

	# 相手の手札カード（裏面スリーブ）を並べる
	var card_w: float = 44.0
	var card_h: float = 62.0
	var gap: float = 8.0
	var start_x: float = 745.0
	var start_y: float = 34.0

	for i in range(opp_hand.size()):
		var c_rect := Rect2(start_x + i * (card_w + gap), start_y, card_w, card_h)
		var c_card: Dictionary = opp_hand[i]
		var orig_owner: int = int(c_card.get("original_owner", opp_player))
		var is_my_piece: bool = (orig_owner == local_player)
		_draw_sleeve_card(c_rect, orig_owner, is_my_piece)


# スリーブ（カード裏面）を描画する（元々の所有者によって先手スリーブ・後手スリーブで色分けする）
func _draw_sleeve_card(rect: Rect2, original_owner: int, is_local_player_piece: bool) -> void:
	# 先手スリーブ: 藍色・紺碧、後手スリーブ: 深紅・茜色
	var bg_color := Color(0.12, 0.20, 0.42) if original_owner == 0 else Color(0.52, 0.14, 0.18)
	var border_color := Color(0.85, 0.72, 0.35)
	if is_local_player_piece:
		border_color = Color(1.0, 0.88, 0.20)

	# スリーブ本体
	draw_rect(rect, bg_color, true)

	# 装飾用の内枠
	var inner_rect := Rect2(rect.position + Vector2(3, 3), rect.size - Vector2(6, 6))
	draw_rect(inner_rect, Color(bg_color.r * 1.25, bg_color.g * 1.25, bg_color.b * 1.25), true)
	draw_rect(inner_rect, Color(border_color.r, border_color.g, border_color.b, 0.45), false, 1.0)

	# スリーブ外枠
	draw_rect(rect, border_color, false, 2.0 if not is_local_player_piece else 2.5)

	# スリーブ中央の紋様（将または自）
	var mark_text := "将"
	var mark_color := Color(border_color.r, border_color.g, border_color.b, 0.70)
	if is_local_player_piece:
		mark_text = "自"
		mark_color = Color(1.0, 0.95, 0.40)
	draw_string(
		JP_FONT,
		rect.position + Vector2(rect.size.x * 0.5 - 7, rect.size.y * 0.5 + 6),
		mark_text,
		HORIZONTAL_ALIGNMENT_CENTER,
		-1,
		14,
		mark_color
	)

	# 相手の手札内に自陣の駒がある場合は「自陣駒」バッジを付与する
	if is_local_player_piece:
		var badge_rect := Rect2(rect.position + Vector2(1, rect.size.y - 15), Vector2(rect.size.x - 2, 14))
		draw_rect(badge_rect, Color(0.85, 0.65, 0.10, 0.9), true)
		draw_string(
			JP_FONT,
			badge_rect.position + Vector2(0, 11),
			"自陣駒",
			HORIZONTAL_ALIGNMENT_CENTER,
			badge_rect.size.x,
			10,
			Color(0.1, 0.1, 0.1)
		)


# 捕獲した駒（奪取した駒）である場合に金色の奪取バッジを描画する
func _draw_captured_badge_if_needed(card: Dictionary, card_rect: Rect2, display_player: int) -> void:
	var is_captured_card: bool = bool(card.get("is_captured", false)) or (card.has("original_owner") and int(card.get("original_owner", display_player)) != display_player)
	if not is_captured_card:
		return

	var badge_w: float = 38.0
	var badge_h: float = 18.0
	var badge_pos := Vector2(card_rect.position.x + card_rect.size.x - badge_w - 4, card_rect.position.y + 4)
	var badge_rect := Rect2(badge_pos, Vector2(badge_w, badge_h))

	draw_rect(badge_rect, Color(0.92, 0.74, 0.20), true)
	draw_rect(badge_rect, Color(0.35, 0.25, 0.05), false, 1.0)
	draw_string(
		JP_FONT,
		badge_pos + Vector2(0, 14),
		"奪取",
		HORIZONTAL_ALIGNMENT_CENTER,
		badge_w,
		11,
		Color(0.12, 0.10, 0.05)
	)


# 直近の対局操作ログを画面右下のパネルに描画する
func _draw_battle_log_panel() -> void:
	var panel_rect := Rect2(Vector2(604, 496), Vector2(260, 72))
	# 背景
	draw_rect(panel_rect, Color(0.08, 0.10, 0.15, 0.85), true)
	draw_rect(panel_rect, Color(0.28, 0.34, 0.45, 0.70), false, 1.0)

	# ヘッダー
	draw_string(
		JP_FONT,
		Vector2(612, 510),
		"対局ログ",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12,
		Color(0.75, 0.82, 0.95)
	)
	draw_string(
		JP_FONT,
		Vector2(804, 510),
		"全履歴 ↗",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		11,
		Color(0.85, 0.72, 0.40)
	)

	if battle_logs.is_empty():
		draw_string(
			JP_FONT,
			Vector2(612, 532),
			"行動履歴はありません",
			HORIZONTAL_ALIGNMENT_LEFT,
			240,
			11,
			Color(0.55, 0.60, 0.70)
		)
		return

	# 直近3件のログを表示する
	var log_count: int = mini(battle_logs.size(), 3)
	var line_y: float = 528.0
	var start_idx: int = battle_logs.size() - log_count
	for i in range(start_idx, battle_logs.size()):
		var entry: Dictionary = battle_logs[i]
		var player_id: int = int(entry.get("player", 0))
		var log_text: String = str(entry.get("text", ""))
		var p_name: String = "先手: " if player_id == 0 else "後手: "
		var line_color: Color = Color(0.45, 0.75, 1.0) if player_id == 0 else Color(1.0, 0.55, 0.50)

		draw_string(
			JP_FONT,
			Vector2(612, line_y),
			p_name + log_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			244,
			11,
			line_color
		)
		line_y += 16.0


func square_rect(square: Vector2i) -> Rect2:
	var col: int
	var row: int
	if _is_board_rotated():
		row = BOARD_SIZE - square.x
		col = square.y - 1
	else:
		col = BOARD_SIZE - square.y
		row = square.x - 1

	return Rect2(
		BOARD_ORIGIN + Vector2(col * CELL_SIZE, row * CELL_SIZE),
		Vector2(CELL_SIZE, CELL_SIZE)
	)

	# 手札の各カードが表示される位置を取得する

# 手札カードの位置を取得する（1行5枚）
func hand_card_rect(hand_index: int) -> Rect2:
	const CARDS_PER_ROW := 4

	# 0～3枚目は1段目、4枚目以降は2段目
	var column: int = hand_index % CARDS_PER_ROW
	var row: int = floori(float(hand_index) / float(CARDS_PER_ROW))

	var card_position := Vector2(
		604.0 + column * (HAND_CARD_SIZE.x + HAND_CARD_GAP),
		155.0 + row * (HAND_CARD_SIZE.y + HAND_CARD_GAP)
	)

	return Rect2(card_position, HAND_CARD_SIZE)


# 次の自ターン開始時に獲得できる予想コスト回復量を計算する
func _calculate_expected_recovery(player: int) -> int:
	var recovery: int = 2

	# 領地マス（(5,2), (5,8)）にある自軍の兵・王・成1体につき+1
	for square in pieces:
		var piece: Dictionary = pieces[square]
		if int(piece.get("owner", -1)) != player:
			continue
		var category: String = str(piece.get("category", ""))
		if category != "兵" and category != "王" and category != "成":
			continue
		if square == Vector2i(5, 2) or square == Vector2i(5, 8):
			recovery += 1

	# 王手を受けている側には救済ボーナス+1
	if CheckRules.is_in_check(pieces, player):
		recovery += 1

	return recovery


func recover_cost(player: int) -> void:
	turn_counts[player] += 1

	var recovery: int = 2

	# 領地マス（2五・8五）にいる自分の兵・王1体につき+1
	for square in pieces:
		var piece: Dictionary = pieces[square]

		if int(piece.get("owner", -1)) != player:
			continue

		var category: String = str(
			piece.get("category", "")
		)

		# 兵と王を集計対象にする
		if category != "兵" and category != "王" and category != "成":
			continue

		if (
			square == Vector2i(5, 2)
			or square == Vector2i(5, 8)
		):
			recovery += 1

	# 王手を受けている側には王手ボーナス+1
	if CheckRules.is_in_check(pieces, player):
		recovery += 1
		print(
			"%sは王手ボーナスを獲得しました。"
			% ("先手" if player == 0 else "後手")
		)

	# 今回のターンで使えるコストを設定
	costs[player] = recovery

	print("%sのコスト：%d（備蓄%d）" % [
		"先手" if player == 0 else "後手",
		costs[player],
		reserves[player]
	])
# ターン終了時に余ったコストを備蓄へ移す
func bank_unused_cost(player: int) -> void:
	var unused: int = costs[player]
	var capacity: int = maxi(0, MAX_RESERVES - reserves[player])
	var banked: int = mini(unused, capacity)
	var discarded: int = unused - banked

	reserves[player] += banked
	costs[player] = 0

	if banked > 0:
		print("%sが未使用コスト%dを備蓄しました。" % [
			"先手" if player == 0 else "後手",
			banked
		])

	if discarded > 0:
		print("備蓄上限によりコスト%dを破棄しました。" % discarded)


# 現在のコストを優先して支払う。不足分は備蓄から支払う
func spend_cost(player: int, amount: int) -> bool:
	if amount < 0:
		return false

	if costs[player] + reserves[player] < amount:
		return false

	var current_payment: int = mini(costs[player], amount)
	costs[player] -= current_payment
	reserves[player] -= amount - current_payment

	return true
	
	# 現在の手番を終了し、相手の手番へ移る
# 手番終了処理
func end_turn() -> void:
	# 手札が5枚を超えている場合は、先に破棄する
	if hands[current_player].size() > 5:
		discard_mode = true
		selected_hand_index = -1
		selected_square = Vector2i(-1, -1)
		pending_wall_square = Vector2i(-1, -1)

		print(
			"手札が上限を超えています。"
			+ "破棄するカードをクリックしてください。"
		)

		queue_redraw()
		return

	_complete_end_turn()


# 実際に手番を終了する処理
func _complete_end_turn() -> void:
	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "end_turn"
		})

	# 手番終了を対局ログに記録する
	_add_battle_log("手番終了", current_player)

	discard_mode = false

	# 現在のプレイヤーの未使用コストを備蓄へ移す
	bank_unused_cost(current_player)

	# 選択状態を解除
	selected_hand_index = -1
	selected_square = Vector2i(-1, -1)
	pending_wall_square = Vector2i(-1, -1)
	public_notice = ""

	# 相手に手番を渡す
	has_moved_this_turn = false
	current_player = 1 - current_player

	# 新しい手番の召喚回数をリセット
	has_summoned_soldier[current_player] = false
	has_summoned_wall[current_player] = false
	has_summoned_trap[current_player] = false

	# 次のプレイヤーのコスト回復とドロー
	recover_cost(current_player)
	draw_card(current_player)

	queue_redraw()

	# CPUの手番になった場合は自動思考を起動する
	if is_cpu_match and current_player == cpu_player_id and not game_over:
		_trigger_cpu_turn_if_needed()
func draw_card(player: int) -> void:
	if decks[player].is_empty():
		print("%sの山札は空です。" % ("先手" if player == 0 else "後手"))
		if shared_test_mode and player == local_test_player and game_initialized:
			_print_local_hand_and_cost("山札切れ")
		return

	var card: Dictionary = decks[player].pop_back()
	hands[player].append(card)

	if shared_test_mode:
		if game_initialized and side_selection_complete:
			if player == local_test_player:
				_print_local_hand_and_cost("ドロー: %s" % card["name"])
			else:
				print("相手がカードを1枚引きました（手札%d枚）" % hands[player].size())
	else:
		print(
			"%sが%sを引きました。"
			% [
				"先手" if player == 0 else "後手",
				card["name"]
			]
		)



# 手札を「兵×2, 銀×1」のような文字列にする
func hand_summary(player: int) -> String:
	var counts: Dictionary = {}

	for card in hands[player]:
		var card_name: String = card["name"]
		counts[card_name] = counts.get(card_name, 0) + 1

	if counts.is_empty():
		return "なし"

	var labels: PackedStringArray = PackedStringArray()

	for card_name in counts:
		labels.append("%s×%d" % [card_name, counts[card_name]])

	return ", ".join(labels)


func is_summonable_piece(card: Dictionary) -> bool:
	var category: String = str(card.get("category", ""))
	return category in ["兵", "壁", "罠"]

func summon_piece(square: Vector2i) -> void:
	if selected_hand_index < 0:
		return

	if selected_hand_index >= hands[current_player].size():
		selected_hand_index = -1
		return

	if pieces.has(square):
		print("駒があるマスには召喚できません。")
		return

	var card: Dictionary = hands[current_player][selected_hand_index]
	var card_name: String = str(card.get("name", ""))
	var category: String = str(card.get("category", ""))
	
		# 二歩の禁止：同じ筋に自分の歩があれば、新たな歩は召喚できない
	if category == "兵" and card_name == "歩":
		for existing_square in pieces:
			var existing_piece: Dictionary = pieces[existing_square]

			if int(existing_piece.get("owner", -1)) != current_player:
				continue

			if str(existing_piece.get("category", "")) != "兵":
				continue

			if str(existing_piece.get("name", "")) != "歩":
				continue

			# Vector2iでは y が筋を表す
			if existing_square.y == square.y:
				print(
					"二歩は禁止です。この筋にはすでに自分の歩があります。"
				)
				return

	if not is_summonable_piece(card):
		print("このカードの召喚処理はまだ実装されていません：", card_name)
		return

	# カテゴリーごとの召喚上限を確認
	match category:
		"兵":
			if has_summoned_soldier[current_player]:
				print("このターンはすでに兵を召喚しています。")
				return
		"壁":
			if has_summoned_wall[current_player]:
				print("このターンはすでに壁を召喚しています。")
				return
		"罠":
			if has_summoned_trap[current_player]:
				print("このターンはすでに罠を召喚しています。")
				return

	var cost: int = int(card.get("cost", 0))
	var available_cost: int = (
		costs[current_player] + reserves[current_player]
	)

	if available_cost < cost:
		print("コストが不足しています。必要：%d、使用可能：%d" % [
			cost,
			available_cost
		])
		return

	var placement_squares: Array[Vector2i] = []
	var wall_length: int = int(card.get("wall_length", 1))

	# 壁の配置処理
	if category == "壁":
		if wall_length == 2:
			
			# 1回目のクリック：馬防柵の1マス目を仮指定
			if pending_wall_square.x == -1:
				if not WallRules.is_valid_wall_square(pieces,square, current_player):
					print("壁は自陣の空きマスにのみ配置できます。")
					return

				pending_wall_square = square

				print(
					"馬防柵の1マス目を選択しました。"
					+ "上下左右の隣接する空きマスをクリックしてください。"
				)

				queue_redraw()
				return

			# 2回目のクリック：隣接するマスを確認
			var first_square: Vector2i = pending_wall_square

			var distance: int = (
				absi(square.x - first_square.x)
				+ absi(square.y - first_square.y)
			)

			if distance != 1:
				print("馬防柵の2マス目は上下左右の隣接マスを選んでください。")
				return

			if not WallRules.is_valid_wall_square(pieces,first_square, current_player):
				print("馬防柵の1マス目が配置できません。Escでキャンセルしてください。")
				return

			if not WallRules.is_valid_wall_square(pieces,square, current_player):
				print("馬防柵の2マス目には配置できません。")
				return

			placement_squares.append(first_square)
			placement_squares.append(square)

		else:
			# 竹束など、1マス分の壁
			if not WallRules.is_valid_wall_square(pieces,square, current_player):
				print("壁は自陣の空きマスにのみ配置できます。")
				return

			placement_squares.append(square)

	else:
		# 兵・罠のその他の配置条件はSummonRulesに委ねる
		var placement_error : String = (
			SummonRules.get_non_wall_placement_error(
				pieces,
				square,
				current_player,
				category
			)
		)
		if placement_error !="":
			print(placement_error)
			return
		
		placement_squares.append(square)

	# すべての配置条件を満たした場合にだけコストを支払う
	if not spend_cost(current_player, cost):
		return

	#	# 壁は2マスとも同じIDを持たせる
	var wall_id: int = -1

	if category == "壁":
		wall_id = next_wall_id
		next_wall_id += 1

	# 2マス壁の配置方向を判定
	var wall_orientation: String = "none"

	if category == "壁" and wall_length == 2:
		var first_placed_square: Vector2i = placement_squares[0]
		var second_placed_square: Vector2i = placement_squares[1]

		if first_placed_square.x == second_placed_square.x:
			wall_orientation = "horizontal"
		else:
			wall_orientation = "vertical"

	# 駒・壁のデータ
	var trap_effect_id := TrapRules.get_effect_id(card)

	var piece_data: Dictionary = {
		"category": category,
		"name": card_name,
		"cost":cost,
		"movement_type": card.get("movement_type", card_name),
		"owner": current_player,
		"wall_length": wall_length,
		"destroy_cost": int(card.get("destroy_cost", 0)),
		"blocks_knight": bool(card.get("blocks_knight", false)),
		"wall_id": wall_id,
		"wall_orientation": wall_orientation,
		"summoned_turn": turn_counts[current_player],
		"trap_effect": trap_effect_id,
		"activation_cost": int(card.get("activation_cost", 0)),
		"attack_cost": int(card.get("attack_cost", 0)),
		"original_owner": int(card.get("original_owner", current_player)),
		"on_summon_effect": str(card.get("on_summon_effect", "")),
		"effect_text": str(card.get("effect_text", "")),
		"is_face_down": category == "罠"
	}

	for placement_square in placement_squares:
		pieces[placement_square] = piece_data.duplicate(true)
	


	# 召喚回数を記録
	match category:
		"兵":
			has_summoned_soldier[current_player] = true
		"壁":
			has_summoned_wall[current_player] = true
		"罠":
			has_summoned_trap[current_player] = true

	if P2PNetwork.is_p2p_match and not _is_remote_action:
		var send_data: Dictionary = {
			"action": "summon",
			"hand_index": selected_hand_index,
			"card_name": card_name,
			"square": [square.x, square.y]
		}
		if pending_wall_square.x != -1:
			send_data["pending_wall_square"] = [pending_wall_square.x, pending_wall_square.y]
		_send_p2p_action(send_data)

	pending_wall_square = Vector2i(-1, -1)

	hands[current_player].remove_at(selected_hand_index)
	selected_hand_index = -1
	_add_battle_log("%s を (%d, %d) に召喚" % [card_name, square.y, square.x], current_player)

	# CPU対局時は相手の召喚カードをカウンティングに記録する
	if is_cpu_match and cpu_player_instance != null:
		if current_player == human_player_id:
			cpu_player_instance.card_counter.record_card_played(card_name)

	print("%sが%sを召喚しました。" % [
		"先手" if current_player == 0 else "後手",
		card_name
	])

	if not str(card.get("on_summon_effect", "")).is_empty():
		_resolve_card_on_summon_effect(current_player, card)

	if shared_test_mode and current_player == local_test_player:
		_print_local_hand_and_cost("召喚")

	queue_redraw()

# 登場時効果の実行を CardEffects に委譲し、ここでは対局状態だけを更新する。
func _resolve_card_on_summon_effect(player: int, summoned_card: Dictionary) -> void:
	if player < 0 or player >= decks.size():
		return

	var effect_id := str(summoned_card.get("on_summon_effect", ""))
	if effect_id.is_empty():
		return

	var top_card: Dictionary = {}
	if not decks[player].is_empty():
		top_card = decks[player][decks[player].size() - 1]

	var result: Dictionary = CardEffects.resolve_on_summon_effect(
		effect_id,
		top_card
	)
	var message := str(result.get("message", "カード効果を処理しました。"))
	public_notice = str(result.get("public_notice", message))
	print(message)

	if str(result.get("action", "none")) == "take_top_card" and not decks[player].is_empty():
		var obtained_card: Dictionary = decks[player].pop_back()
		obtained_card["owner"] = player
		hands[player].append(obtained_card)
		print("公開カードを%sの手札に加えました。" % ("先手" if player == 0 else "後手"))

	queue_redraw()

func can_move_shape(
	from_square: Vector2i,
	to_square: Vector2i,
	piece: Dictionary
) -> bool:
	return MovementRules.can_move_shape(from_square, to_square, piece)

func is_sliding_piece(piece_name: String) -> bool:
	return bool(CardDatabase.get_card(piece_name).get("is_sliding", false)) or piece_name in ["香", "角", "飛", "馬", "龍"]


func path_is_clear(from: Vector2i, to: Vector2i) -> bool:
	var piece_data: Dictionary = pieces[from]
	var moving_piece_name: String = str(piece_data.get("name", ""))

	var is_sliding: bool = bool(piece_data.get("is_sliding", false)) or is_sliding_piece(moving_piece_name)
	if not is_sliding:
		return true

	var dx: int = to.x - from.x
	var dy: int = to.y - from.y

	# 馬や龍の1マス移動時は遮る中間マスが存在しないため通過可能である
	if maxi(absi(dx), absi(dy)) <= 1:
		return true

	var step_x: int = signi(dx)
	var step_y: int = signi(dy)
	var pos: Vector2i = from + Vector2i(step_x, step_y)

	while pos != to:
		if pieces.has(pos):
			var blocking_piece: Dictionary = pieces[pos]

			# 罠は移動経路を塞がない
			if str(blocking_piece.get("category", "")) == "罠":
				pos += Vector2i(step_x, step_y)
				continue

			# 罠以外の駒や壁は移動経路を塞ぐ
			return false

		pos += Vector2i(step_x, step_y)

	return true
# 隣接する壁の破壊を試みる
func try_destroy_wall(
	from_square: Vector2i,
	wall_square: Vector2i
) -> void:
	# 壁破壊は移動・攻撃・罠の手動起動と同じ行動枠を使う。
	if has_moved_this_turn:
		print("このターンはすでに移動または移動の代わりの行動を行っています。")
		return

	if not WallRules.can_destroy_wall(
		pieces,
		from_square,
		wall_square,
		current_player
	):
		print("自分の駒で上下左右に隣接する壁を選択してください。")
		return

	var wall_piece: Dictionary = pieces[wall_square]

	var destroy_cost: int = int(wall_piece.get("destroy_cost", 0))
	var available_cost: int = (
		costs[current_player] + reserves[current_player]
	)

	if available_cost < destroy_cost:
		print(
			"壁の破壊コストが不足しています。必要：%d、使用可能：%d"
			% [destroy_cost, available_cost]
		)
		return

	# 破壊コストを支払う
	if not spend_cost(current_player, destroy_cost):
		return

	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "destroy_wall",
			"from": [from_square.x, from_square.y],
			"wall": [wall_square.x, wall_square.y]
		})

	var wall_name: String = str(wall_piece.get("name", "壁"))
	var wall_id: int = int(wall_piece.get("wall_id", -1))

	# 馬防柵など、複数マスを占有する壁はまとめて除去する
	var squares_to_remove: Array[Vector2i] = []

	if wall_id >= 1:
		for candidate_square in pieces:
			var candidate_piece: Dictionary = pieces[candidate_square]

			if candidate_piece.get("category", "") != "壁":
				continue

			if int(candidate_piece.get("wall_id", -1)) == wall_id:
				squares_to_remove.append(candidate_square)
	else:
		# wall_idのない旧データはクリックされたマスだけを除去
		squares_to_remove.append(wall_square)

	for remove_square in squares_to_remove:
		pieces.erase(remove_square)

	print(
		"%sが%sを破壊しました。コストを%d支払いました。"
		% [
			"先手" if current_player == 0 else "後手",
			wall_name,
			destroy_cost
		]
	)

	# 壁の破壊は移動の代わりの行動。行動枠を消費するが、
	# 手番そのものは終了せず、召喚などの残りの行動を続けられる。
	selected_square = Vector2i(-1, -1)
	has_moved_this_turn = true
	if shared_test_mode and current_player == local_test_player:
		_print_local_hand_and_cost("壁破壊")
	queue_redraw()

func is_knight_blocked_by_fence(
	from_square: Vector2i,
	to_square: Vector2i,
	_moving_piece: Dictionary
) -> bool:
	return WallRules.blocks_path(pieces, from_square, to_square)

func can_move(from: Vector2i, to: Vector2i) -> bool:
	if from == to or not pieces.has(from):
		return false

	if to.x < 1 or to.x > BOARD_SIZE:
		return false
	if to.y < 1 or to.y > BOARD_SIZE:
		return false

	var moving_piece: Dictionary = pieces[from]
	
		# このターンに召喚した兵は移動できない
	if str(moving_piece.get("category", "")) == "兵":
		var summoned_turn: int = int(
			moving_piece.get("summoned_turn", -1)
		)

		if (
			summoned_turn == turn_counts[current_player]
			and int(moving_piece.get("owner", -1)) == current_player
		):
			return false

	if pieces.has(to):
		var target_piece: Dictionary = pieces[to]
		var target_category: String = str(
			target_piece.get("category", "")
		)

		# 壁は通常の移動や捕獲では取り除けない
		if target_category == "壁":
			return false

		# 罠は通常の捕獲対象ではない。該当する駒が踏んだ場合のみ移動先にできる。
		if target_category == "罠":
			if not TrapRules.can_enter_trap_square(target_piece, moving_piece):
				return false
		else:
			# 罠以外の味方の駒があるマスには移動できない
			if int(target_piece.get("owner", -1)) == int(
				moving_piece.get("owner", -2)
			):
				return false

	# 馬防柵が桂馬の跳躍を阻止する場合は移動できない
	if is_knight_blocked_by_fence(from, to, moving_piece):
		return false

	return (
		can_move_shape(from, to, moving_piece)
		and path_is_clear(from, to)
	)
# 各プレイヤーの成デッキを初期化する。先手・後手で別々の構成を使う。
func initialize_promotion_decks() -> void:
	for player in range(2):
		promotion_decks[player] = []
		var names_to_use: Array = INITIAL_PROMOTION_DECK_NAMES
		if player < active_promotion_deck_names_by_player.size():
			var configured_names: Variant = active_promotion_deck_names_by_player[player]
			if configured_names is Array and not configured_names.is_empty():
				names_to_use = configured_names

		for card_name in names_to_use:
			var card: Dictionary = CardDatabase.get_card(str(card_name))
			if card.is_empty():
				push_error("成カードのデータがありません: " + str(card_name))
				continue
			card["owner"] = player
			promotion_decks[player].append(card)


# 成りの選択UIは PromotionChoiceDialog.gd に分離する。
func initialize_promotion_dialog() -> void:
	promotion_dialog = PromotionChoiceDialog.new()
	promotion_dialog.promotion_selected.connect(_on_promotion_selected)
	promotion_dialog.promotion_declined.connect(_on_promotion_declined)
	add_child(promotion_dialog)


# 成デッキのカード名一覧を取得する
func promotion_deck_summary(player: int) -> String:
	var names: PackedStringArray = PackedStringArray()

	for card in promotion_decks[player]:
		names.append(str(card.get("name", "?")))

	if names.is_empty():
		return "なし"

	return "、".join(names)

# 指定したマスが相手陣かどうか
func is_enemy_territory(
	square: Vector2i,
	player: int
) -> bool:
	if player == 0:
		return square.x <= 3

	if player == 1:
		return square.x >= 7

	return false


# 成りが可能なら、確認ダイアログを表示する
func offer_promotion(
	square: Vector2i,
	piece: Dictionary
) -> void:
	if str(piece.get("category", "")) != "兵":
		return

	var player: int = int(piece.get("owner", -1))
	if player != current_player:
		return
	if not is_enemy_territory(square, player):
		return

	# カード定義から成り先候補を取得。旧形式 promotion_card も利用できる。
	var base_card: Dictionary = CardDatabase.get_card(str(piece.get("name", "")))
	var raw_candidates: Variant = base_card.get("promotion_cards", [])
	var candidate_names: Array[String] = []
	if raw_candidates is Array:
		for raw_name in raw_candidates:
			var candidate_name := str(raw_name)
			if not candidate_name.is_empty() and not candidate_names.has(candidate_name):
				candidate_names.append(candidate_name)
	if candidate_names.is_empty():
		var legacy_name := str(base_card.get("promotion_card", ""))
		if not legacy_name.is_empty():
			candidate_names.append(legacy_name)
	if candidate_names.is_empty():
		return

	# 実際に自分の成デッキに残っている成カードだけを選択肢にする。
	var available_names: Array[String] = []
	for candidate_name in candidate_names:
		for promotion_card in promotion_decks[player]:
			if str(promotion_card.get("name", "")) == candidate_name:
				available_names.append(candidate_name)
				break
	if available_names.is_empty():
		return

	pending_promotion_square = square
	pending_promotion_card_name = ""
	pending_promotion_card_names = available_names.duplicate()
	if P2PNetwork.is_p2p_match and current_player != P2PNetwork.local_player_id:
		print("相手が成りの選択中である")
		return
	if is_cpu_match and current_player == cpu_player_id:
		_handle_cpu_promotion_decision()
		return
	promotion_dialog.show_for_piece(str(piece.get("name", "駒")), available_names)


# UIで成り先が直接選ばれた場合。盤上への反映は既存の成り処理に委ねる。
func _on_promotion_selected(promotion_name: String) -> void:
	if not pending_promotion_card_names.has(promotion_name):
		return
	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "promotion",
			"choice": promotion_name
		})
	pending_promotion_card_name = promotion_name
	_on_promotion_confirmed()


# 成りを選ばなかった場合
func _on_promotion_declined() -> void:
	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "promotion",
			"choice": ""
		})
	pending_promotion_square = Vector2i(-1, -1)
	pending_promotion_card_name = ""
	pending_promotion_card_names.clear()

	print("成らずを選択しました。")

	queue_redraw()


# 成ることを選んだ場合
func _on_promotion_confirmed() -> void:
	var square: Vector2i = pending_promotion_square

	if not pieces.has(square):
		pending_promotion_square = Vector2i(-1, -1)
		pending_promotion_card_name = ""
		pending_promotion_card_names.clear()
		return

	var original_piece: Dictionary = pieces[square]
	var player: int = int(original_piece.get("owner", -1))

	if player < 0 or player > 1:
		pending_promotion_square = Vector2i(-1, -1)
		pending_promotion_card_name = ""
		pending_promotion_card_names.clear()
		return

	var promotion_name: String = pending_promotion_card_name
	if promotion_name.is_empty() or not pending_promotion_card_names.has(promotion_name):
		pending_promotion_square = Vector2i(-1, -1)
		pending_promotion_card_name = ""
		pending_promotion_card_names.clear()
		return
	var deck_index: int = -1

	# 対応する成カードの位置を検索する
	for i in range(promotion_decks[player].size()):
		if str(
			promotion_decks[player][i].get("name", "")
		) == promotion_name:
			deck_index = i
			break

	if deck_index == -1:
		print("対応する成カードが成デッキにありません。")
		pending_promotion_square = Vector2i(-1, -1)
		pending_promotion_card_name = ""
		pending_promotion_card_names.clear()
		queue_redraw()
		return

	# 成る前の駒名を記録する。元の駒カードは、この時点では手札に戻さない。
	var original_name: String = str(
		original_piece.get("name", "")
	)

	# 成カードを成デッキから盤上へ移す
	var promoted_piece: Dictionary = (
		promotion_decks[player].pop_at(deck_index)
	)

	promoted_piece["owner"] = player
	promoted_piece["summoned_turn"] = int(
		original_piece.get("summoned_turn", -1)
	)
	promoted_piece["is_face_down"] = false
	# 成駒が捕獲されたとき、元の駒を捕獲者の手札へ加えるための情報
	promoted_piece["base_piece_name"] = original_name

	pieces[square] = promoted_piece

	print(
		"%sが%sに成りました。元の%sは手札に戻りません。"
		% [
			"先手" if player == 0 else "後手",
			promotion_name,
			original_name
		]
	)

	pending_promotion_square = Vector2i(-1, -1)
	pending_promotion_card_name = ""
	pending_promotion_card_names.clear()
	queue_redraw()

# 新しい罠の効果IDを判定する。
func _is_special_trap_effect(effect_id: String) -> bool:
	return TrapRules.is_special_effect(effect_id)

func _get_trap_effect_id(trap_piece: Dictionary) -> String:
	return TrapRules.get_effect_id(trap_piece)

func _is_special_trap_target(target_piece: Dictionary, trap_owner: int) -> bool:
	return TrapRules.is_special_target(target_piece, trap_owner)

func _get_traps_triggered_by_move(
	from_square: Vector2i,
	to_square: Vector2i,
	moving_piece: Dictionary
) -> Array[Vector2i]:
	return TrapRules.get_triggered_traps(
		pieces,
		from_square,
		to_square,
		moving_piece,
		BOARD_SIZE
	)

func _process_traps_before_move(
	from_square: Vector2i,
	to_square: Vector2i,
	moving_piece: Dictionary,
	triggered_traps: Array[Vector2i],
	start_index: int
) -> bool:
	for trap_index in range(start_index, triggered_traps.size()):
		var trap_square: Vector2i = triggered_traps[trap_index]
		if not pieces.has(trap_square):
			continue

		var trap_piece: Dictionary = pieces[trap_square]
		var trap_effect := TrapRules.get_effect_id(trap_piece)

		if TrapRules.is_special_effect(trap_effect):
			if TrapRules.should_auto_trigger(trap_piece, moving_piece):
				_begin_special_trap_activation(
					trap_square,
					trap_piece,
					true,
					from_square,
					to_square,
					moving_piece,
					triggered_traps,
					trap_index + 1
				)
				return true
			continue

		# 既存の罠も、発動可否と結果はTrapRulesに判定を委ねる。
		var effect_result: Dictionary = TrapRules.resolve_trap_effect(
			trap_piece,
			moving_piece
		)
		if not bool(effect_result.get("triggered", false)):
			continue

		if bool(effect_result.get("consume_trap", false)):
			pieces.erase(trap_square)
		print(str(effect_result.get("message", "罠が発動しました。")))
		var piece_outcome := str(effect_result.get("piece_outcome", "none"))
		match piece_outcome:
			"destroy":
				pieces.erase(from_square)
				var moving_category := str(moving_piece.get("category", ""))
				var moving_name := str(moving_piece.get("name", "兵"))
				if moving_category == "王":
					game_over = true
					winner = 1 - current_player
					print("王が罠によって倒れました。")
					print("%sの勝利！" % ("先手" if winner == 0 else "後手"))
				else:
					print("%sが罠によって破壊されました。" % moving_name)
				selected_square = Vector2i(-1, -1)
				has_moved_this_turn = true
				if shared_test_mode and current_player == local_test_player:
					_print_local_hand_and_cost("罠発動")
				queue_redraw()
				return true
			"none":
				pass
			_:
				push_warning("未対応の罠効果です: " + piece_outcome)
	return false

func _perform_archer_attack() -> void:
	if selected_square.x < 1 or not pieces.has(selected_square):
		print("攻撃する弓手または成弓を先に選択してください。")
		return

	var archer: Dictionary = pieces[selected_square]
	if int(archer.get("owner", -1)) != current_player:
		print("自分の弓手または成弓を選択してください。")
		return
	if not AttackRules.is_archer(archer):
		print("選択中の駒は攻撃できません。弓手または成弓を選択してください。")
		return
	if has_moved_this_turn:
		print("このターンはすでに移動または移動の代わりの行動を行っています。")
		return

	var attack_cost := int(archer.get("attack_cost", 1))
	var available_cost := costs[current_player] + reserves[current_player]
	if available_cost < attack_cost:
		print("攻撃コストが不足しています。必要：%d、使用可能：%d" % [attack_cost, available_cost])
		return

	var target_square := _get_archer_attack_target_square(selected_square)
	if target_square.x < 1 or not pieces.has(target_square):
		print("正面2マス先に攻撃対象がいません。攻撃コストは消費しません。")
		return
	var target_piece: Dictionary = pieces[target_square]
	if int(target_piece.get("owner", -1)) != 1 - current_player:
		print("攻撃対象は敵の駒ではありません。")
		return
	if not spend_cost(current_player, attack_cost):
		return

	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "archer_attack",
			"square": [selected_square.x, selected_square.y]
		})

	has_moved_this_turn = true
	selected_square = Vector2i(-1, -1)
	selected_hand_index = -1
	_send_enemy_piece_to_graveyard(target_square, current_player, attack_cost)
	if shared_test_mode and current_player == local_test_player:
		_print_local_hand_and_cost("弓手攻撃")
	queue_redraw()


func _send_enemy_piece_to_graveyard(target_square: Vector2i, attacker: int, paid_cost: int) -> void:
	if not pieces.has(target_square):
		return
	var target_piece: Dictionary = pieces[target_square]
	var target_owner := int(target_piece.get("owner", -1))
	if target_owner != 1 - attacker:
		return

	var target_name := str(target_piece.get("name", "駒"))
	var target_category := str(target_piece.get("category", ""))
	var wall_id := int(target_piece.get("wall_id", -1))
	graveyard.append(target_piece.duplicate(true))

	# 2マス構成の壁は1つの壁として扱い、両方のマスを除去する。
	if target_category == "壁" and wall_id >= 1:
		var wall_squares: Array[Vector2i] = []
		for square in pieces:
			var piece_at_square: Dictionary = pieces[square]
			if str(piece_at_square.get("category", "")) == "壁" and int(piece_at_square.get("wall_id", -1)) == wall_id:
				wall_squares.append(square)
		for square in wall_squares:
			pieces.erase(square)
	else:
		pieces.erase(target_square)

	print("%sの攻撃：%sを墓地に送りました。攻撃コスト%dを支払いました。" % ["先手" if attacker == 0 else "後手", target_name, paid_cost])
	_add_battle_log("攻撃により (%d, %d) の %s を撃破" % [target_square.y, target_square.x, target_name], attacker)
	if target_category == "王" or target_name == "王":
		game_over = true
		winner = attacker
		print("王が弓手／成弓の攻撃で墓地に送られました。")
		print("%sの勝利！" % ("先手" if winner == 0 else "後手"))


# 選択中の伏兵・石落としをFキーで手動起動する。
func _activate_selected_special_trap() -> void:
	if selected_square.x < 1 or not pieces.has(selected_square):
		return
	var trap_piece: Dictionary = pieces[selected_square]
	if str(trap_piece.get("category", "")) != "罠":
		return
	if int(trap_piece.get("owner", -1)) != current_player:
		print("自分が設置した罠だけ起動できます。")
		return
	var effect_id := _get_trap_effect_id(trap_piece)
	if not _is_special_trap_effect(effect_id):
		print("この罠は手動起動に対応していません。")
		return
	if has_moved_this_turn:
		print("このターンはすでに移動または罠の起動を行っています。")
		return

	var activation_cost := int(trap_piece.get("activation_cost", 1))
	if not spend_cost(current_player, activation_cost):
		print("罠の起動コストが不足しています。必要：%d" % activation_cost)
		return

	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "activate_trap",
			"square": [selected_square.x, selected_square.y]
		})

	has_moved_this_turn = true
	var no_traps: Array[Vector2i] = []
	_begin_special_trap_activation(
		selected_square,
		trap_piece,
		false,
		Vector2i(-1, -1),
		Vector2i(-1, -1),
		{},
		no_traps,
		0
	)


func _begin_special_trap_activation(
	trap_square: Vector2i,
	trap_piece: Dictionary,
	automatic: bool,
	move_from: Vector2i,
	move_to: Vector2i,
	moving_piece: Dictionary,
	triggered_traps: Array[Vector2i],
	next_index: int
) -> void:
	var trap_snapshot: Dictionary = trap_piece.duplicate(true)
	var trap_owner := int(trap_snapshot.get("owner", -1))
	var ignored_square := move_from if automatic else Vector2i(-1, -1)
	var activation: Dictionary = TrapRules.prepare_special_activation(
		pieces,
		trap_square,
		trap_snapshot,
		trap_owner,
		ignored_square,
		BOARD_SIZE
	)
	var effect_id := TrapRules.get_effect_id(trap_snapshot)
	var mode := str(activation.get("mode", "none"))

	# Dictionary.get() returns Variant, so transfer candidates explicitly into a typed array.
	var ambush_candidates: Array[Vector2i] = []
	var raw_candidates: Variant = activation.get("candidates", [])
	if raw_candidates is Array:
		for raw_candidate in raw_candidates:
			if raw_candidate is Vector2i:
				ambush_candidates.append(raw_candidate)

	var single_target: Vector2i = Vector2i(-1, -1)
	var raw_target: Variant = activation.get("target_square", Vector2i(-1, -1))
	if raw_target is Vector2i:
		single_target = raw_target

	# 伏せ罠は一度発動したら消費される。自動発動は起動コスト不要。
	pieces.erase(trap_square)
	pending_special_trap_effect = effect_id
	pending_special_trap_mode = mode
	pending_special_trap_square = trap_square
	pending_special_trap_owner = trap_owner
	pending_special_trap_name = str(trap_snapshot.get("name", "罠"))
	pending_special_trap_candidates = ambush_candidates
	pending_special_trap_automatic = automatic
	pending_special_trap_move_from = move_from
	pending_special_trap_move_to = move_to
	pending_special_trap_moving_piece = moving_piece.duplicate(true)
	pending_special_trap_triggered_traps = triggered_traps.duplicate()
	pending_special_trap_next_index = next_index
	selected_square = Vector2i(-1, -1)
	selected_hand_index = -1
	pending_wall_square = Vector2i(-1, -1)

	print("%sが発動しました。" % str(trap_snapshot.get("name", "罠")))
	if shared_test_mode and current_player == local_test_player:
		_print_local_hand_and_cost("罠起動")
	match mode:
		"choose_target":
			if ambush_candidates.is_empty():
				print("墓地送りの対象がいません。")
				_finish_pending_special_trap(Vector2i(-1, -1))
			else:
				pending_special_trap_waiting_for_target = true
				if is_cpu_match and trap_owner == cpu_player_id:
					# 罠の所有者がCPUの場合は即座に最善対象を自動選択する
					_handle_cpu_special_trap_selection()
				else:
					print("墓地に送る敵駒をクリックしてください。見送る場合はEscを押してください。")
					queue_redraw()
		"single_target":
			if single_target.x >= 1:
				_send_piece_to_graveyard(single_target, trap_owner)
			else:
				print("対象となる敵駒はいません。")
			_finish_pending_special_trap(Vector2i(-1, -1))
		_:
			push_warning("罠の発動方式を判定できません: " + effect_id)
			_finish_pending_special_trap(Vector2i(-1, -1))


func _send_piece_to_graveyard(target_square: Vector2i, trap_owner: int) -> void:
	if not pieces.has(target_square):
		return
	var target_piece: Dictionary = pieces[target_square]
	if not _is_special_trap_target(target_piece, trap_owner):
		return
	var target_name := str(target_piece.get("name", "駒"))
	var target_owner := int(target_piece.get("owner", -1))
	var target_category := str(target_piece.get("category", ""))
	graveyard.append(target_piece.duplicate(true))
	pieces.erase(target_square)
	print("%sの%sを墓地に送りました。" % ["先手" if target_owner == 0 else "後手", target_name])

	# 王が墓地に送られた場合も、通常の王捕獲と同様に即時決着とする。
	if target_category == "王" or target_name == "王":
		game_over = true
		winner = trap_owner
		print("王が罠によって墓地に送られました。")
		print("%sの勝利！" % ("先手" if winner == 0 else "後手"))


func _handle_pending_special_trap_input(event: InputEvent) -> void:
	# 罠の所有者のみが対象選択および見送りの操作を行える（被害者側の不正操作を防止する）
	var is_owner := false
	if is_cpu_match and pending_special_trap_owner == human_player_id:
		is_owner = true
	elif P2PNetwork.is_p2p_match and pending_special_trap_owner == P2PNetwork.local_player_id:
		is_owner = true
	elif not is_cpu_match and not P2PNetwork.is_p2p_match and pending_special_trap_owner == current_player:
		is_owner = true

	if not is_owner:
		return

	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		if event.keycode == KEY_ESCAPE:
			_finish_pending_special_trap(Vector2i(-1, -1))
		return

	if not (event is InputEventMouseButton):
		return
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return

	var mouse_pos: Vector2 = to_local(event.position)
	var relative: Vector2 = mouse_pos - BOARD_ORIGIN
	if relative.x < 0.0 or relative.y < 0.0:
		return
	var col := int(relative.x / CELL_SIZE)
	var row := int(relative.y / CELL_SIZE)
	if row < 0 or row >= BOARD_SIZE or col < 0 or col >= BOARD_SIZE:
		return
	var chosen_square := _screen_cell_to_square(row, col)
	if pending_special_trap_candidates.has(chosen_square):
		_finish_pending_special_trap(chosen_square)


func _finish_pending_special_trap(chosen_square: Vector2i) -> void:
	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "trap_target",
			"chosen_square": [chosen_square.x, chosen_square.y]
		})

	var mode := pending_special_trap_mode
	var trap_owner := pending_special_trap_owner
	var candidates: Array[Vector2i] = pending_special_trap_candidates.duplicate()
	var automatic := pending_special_trap_automatic
	var move_from := pending_special_trap_move_from
	var move_to := pending_special_trap_move_to
	var moving_piece: Dictionary = pending_special_trap_moving_piece.duplicate(true)
	var triggered_traps: Array[Vector2i] = pending_special_trap_triggered_traps.duplicate()
	var next_index := pending_special_trap_next_index

	if mode == "choose_target":
		if chosen_square.x >= 1 and candidates.has(chosen_square) and pieces.has(chosen_square):
			var target_piece: Dictionary = pieces[chosen_square]
			if TrapRules.is_special_target(target_piece, trap_owner):
				_send_piece_to_graveyard(chosen_square, trap_owner)
			else:
				print("対象が無効になったため、墓地送りを行いませんでした。")
		else:
			print("墓地送りを見送りました。")

	pending_special_trap_waiting_for_target = false
	pending_special_trap_effect = ""
	pending_special_trap_mode = ""
	pending_special_trap_square = Vector2i(-1, -1)
	pending_special_trap_owner = -1
	pending_special_trap_name = ""
	pending_special_trap_candidates.clear()
	pending_special_trap_automatic = false
	pending_special_trap_move_from = Vector2i(-1, -1)
	pending_special_trap_move_to = Vector2i(-1, -1)
	pending_special_trap_moving_piece.clear()
	pending_special_trap_triggered_traps.clear()
	pending_special_trap_next_index = 0

	# 効果で王が墓地に送られた場合、発動のきっかけになった移動も続行しない。
	if game_over:
		selected_square = Vector2i(-1, -1)
		selected_hand_index = -1
		queue_redraw()
		return

	if automatic:
		if _process_traps_before_move(move_from, move_to, moving_piece, triggered_traps, next_index):
			queue_redraw()
			return
		_complete_piece_move(move_from, move_to, moving_piece)
		# CPU対局時にCPUの駒が移動して罠処理が完了した場合、CPUの思考を再開する
		if is_cpu_match and current_player == cpu_player_id and not game_over:
			is_cpu_thinking = false
			queue_redraw()
			await get_tree().create_timer(0.35).timeout
			_trigger_cpu_turn_if_needed()
	else:
		selected_square = Vector2i(-1, -1)
		selected_hand_index = -1
		queue_redraw()
		# 手動起動の場合も、CPUが起動したなら次の手番思考を再開する
		if is_cpu_match and current_player == cpu_player_id and not game_over:
			is_cpu_thinking = false
			await get_tree().create_timer(0.35).timeout
			_trigger_cpu_turn_if_needed()

func _draw_special_trap_target_highlights() -> void:
	if not pending_special_trap_waiting_for_target:
		return
	for target_square in pending_special_trap_candidates:
		var target_center: Vector2 = square_rect(target_square).get_center()
		draw_circle(target_center, 20.0, Color(1.0, 0.65, 0.08, 0.18))
		draw_arc(target_center, 18.0, 0.0, TAU, 24, Color(1.0, 0.45, 0.05, 0.98), 3.0)


# 移動元から移動先へ駒を動かし、通常の捕獲と成り判定を行う。
func _complete_piece_move(from_square: Vector2i, to_square: Vector2i, moving_piece: Dictionary) -> void:
	# 最終保険：移動先の伏兵／石落としを通常の捕獲処理へ渡さず、罠発動を優先する。
	if pieces.has(to_square):
		var destination_piece: Dictionary = pieces[to_square]
		var destination_effect := _get_trap_effect_id(destination_piece)
		if (
			str(destination_piece.get("category", "")) == "罠"
			and _is_special_trap_effect(destination_effect)
			and TrapRules.should_auto_trigger(destination_piece, moving_piece)
		):
			_begin_special_trap_activation(
				to_square,
				destination_piece,
				true,
				from_square,
				to_square,
				moving_piece,
				[],
				0
			)
			return

	if pieces.has(to_square):
		var target_piece: Dictionary = pieces[to_square]
		var target_category: String = str(target_piece.get("category", ""))
		if target_category == "罠":
			print("罠は通常の捕獲対象ではありません。")
			selected_square = Vector2i(-1, -1)
			queue_redraw()
			return

		if str(target_piece.get("name", "")) == "王":
			game_over = true
			winner = current_player
			print("%sの勝利！" % ("先手" if winner == 0 else "後手"))
		elif target_category == "成":
			var original_owner: int = int(target_piece.get("owner", -1))
			var promotion_name: String = str(target_piece.get("name", ""))
			var promotion_definition: Dictionary = CardDatabase.get_card(promotion_name)
			var base_piece_name: String = str(target_piece.get("base_piece_name", promotion_definition.get("promotes_from", "")))
			if original_owner >= 0 and original_owner <= 1:
				if not promotion_definition.is_empty():
					promotion_definition["owner"] = original_owner
					promotion_decks[original_owner].append(promotion_definition)
					print("捕獲された%sは、元の所有者の成デッキに戻りました。" % promotion_name)
				else:
					push_error("成カードのデータが見つかりません: " + promotion_name)
			var base_card: Dictionary = CardDatabase.get_card(base_piece_name)
			if not base_card.is_empty():
				base_card["owner"] = current_player
				base_card["original_owner"] = int(target_piece.get("original_owner", original_owner))
				base_card["is_captured"] = true
				hands[current_player].append(base_card)
				_add_battle_log("%s を捕獲（%s を獲得）" % [promotion_name, base_piece_name], current_player)
				print("%sが%sを捕獲し、元の駒%sを手札に加えました。" % ["先手" if current_player == 0 else "後手", promotion_name, base_piece_name])
			else:
				push_error("成駒の元の駒データが見つかりません: " + base_piece_name)
		else:
			var captured_card: Dictionary = target_piece.duplicate(true)
			captured_card["owner"] = current_player
			captured_card["original_owner"] = int(target_piece.get("original_owner", 1 - current_player))
			captured_card["is_captured"] = true
			hands[current_player].append(captured_card)
			_add_battle_log("%s を捕獲して手札に追加" % str(target_piece.get("name", "?")), current_player)
			print("%sが%sを捕獲し、手札に加えました。" % ["先手" if current_player == 0 else "後手", str(target_piece.get("name", "?"))])
	else:
		_add_battle_log("%s を (%d, %d) へ移動" % [str(moving_piece.get("name", "駒")), to_square.y, to_square.x], current_player)

	last_move_from = from_square
	last_move_to = to_square
	pieces.erase(from_square)
	pieces[to_square] = moving_piece
	selected_square = Vector2i(-1, -1)
	has_moved_this_turn = true
	if not game_over:
		offer_promotion(to_square, moving_piece)
	if shared_test_mode and current_player == local_test_player:
		_print_local_hand_and_cost("駒移動")
	queue_redraw()


func _input(event: InputEvent) -> void:
	# ヘルプダイアログや成デッキ確認ダイアログ、対局ログダイアログが開いている場合のEscキー処理
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if help_dialog_layer != null or promotion_deck_dialog_layer != null or battle_log_dialog_layer != null:
			_hide_help_dialog()
			_hide_promotion_deck_dialog()
			_hide_battle_log_dialog()
			get_viewport().set_input_as_handled()
			return

	if not shared_test_mode:
		if deck_selection_layer != null and is_instance_valid(deck_selection_layer):
			return
	else:
		if not side_selection_complete:
			return

	# P2P対局時の操作権制御
	if P2PNetwork.is_p2p_match:
		if _p2p_disconnected or p2p_overlay_layer != null or disconnect_dialog_layer != null or reconnect_dialog_layer != null:
			return
		# 伏兵・石落としの対象選択待ち
		if pending_special_trap_waiting_for_target:
			if pending_special_trap_owner != P2PNetwork.local_player_id:
				return
			_handle_pending_special_trap_input(event)
			return
		# 相手手番中は入力を無視する
		if current_player != P2PNetwork.local_player_id:
			return

	# CPU対局時の操作権制御
	if is_cpu_match:
		# 伏兵・石落としの対象選択待ち
		if pending_special_trap_waiting_for_target:
			if pending_special_trap_owner == cpu_player_id:
				return
			_handle_pending_special_trap_input(event)
			return
		# CPU手番中は入力を無視する
		if current_player == cpu_player_id:
			return

	if pending_special_trap_waiting_for_target:
		_handle_pending_special_trap_input(event)
		return

	if game_over:
		return

	# キーボード操作
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return

		if shared_test_mode and event.keycode == KEY_F2:
			_print_local_promotion_deck()
			return

		if shared_test_mode:
			var hand_number: int = _hand_number_from_key(event.keycode)
			if hand_number > 0:
				_select_current_hand_by_number(hand_number)
				return
		# Esc：選択をキャンセル
		if event.keycode == KEY_ESCAPE:
			var had_selection: bool = (
				selected_hand_index >= 0
				or selected_square.x != -1
			)

			selected_hand_index = -1
			selected_square = Vector2i(-1, -1)
			pending_wall_square = Vector2i(-1, -1)

			pending_discard_hand_number = 0
			if had_selection:
				print("選択をキャンセルしました。")
			else:
				print("選択中の項目はありません。")

			queue_redraw()
			return

		# Space：手番をスキップ
		if event.keycode == KEY_SPACE:
			print("%sが手番をスキップしました。" % (
				"先手" if current_player == 0 else "後手"
			))
			end_turn()
			return

		# F：選択中の伏兵・石落としを、移動の代わりに起動する。
		if event.keycode == KEY_F:
			_activate_selected_special_trap()
			return

		# A：選択中の弓手で、正面2マス先の敵駒を攻撃する。
		if event.keycode == KEY_A:
			_perform_archer_attack()
			return

		return

	# ここから下は従来のマウス操作
	if not (event is InputEventMouseButton):
		return
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return

	var pos: Vector2 = to_local(event.position)
	
	# 手札のカードを直接クリックして選択する
	# 手札のカードを直接クリックして選択（通常対局モードのみ）
	if not shared_test_mode:
		# 手札のカードをクリック
		for hand_index in range(hands[current_player].size()):
			var card_rect: Rect2 = hand_card_rect(hand_index)

			if card_rect.has_point(pos):
				# 破棄モード中なら、クリックしたカードを破棄
				if discard_mode:
					var discarded_card: Dictionary = (
						hands[current_player][hand_index]
					)

					var discarded_name: String = str(
						discarded_card.get("name", "?")
					)

					if P2PNetwork.is_p2p_match and not _is_remote_action:
						_send_p2p_action({
							"action": "discard",
							"hand_index": hand_index
						})

					hands[current_player].remove_at(hand_index)
					selected_hand_index = -1
	
					print(
						"%sを破棄しました。手札：%d枚"
						% [
							discarded_name,
							hands[current_player].size()
						]
					)
	
					# 上限以内になったら手番を終了
					if hands[current_player].size() <= 5:
						_complete_end_turn()
					else:
						print("さらに破棄するカードを選んでください。")
						queue_redraw()
	
					return
	
				# 通常時：カードを選択・選択解除
				if selected_hand_index == hand_index:
					selected_hand_index = -1
					print("カードの選択を解除しました。")
				else:
					selected_hand_index = hand_index
					print(
						"召喚候補：",
						hands[current_player][hand_index]["name"]
					)
	
				selected_square = Vector2i(-1, -1)
				pending_wall_square = Vector2i(-1, -1)
	
				queue_redraw()
				return
	
		# 破棄モード中は盤面操作を受け付けない
	if discard_mode:
		return		
		
		
		
	var relative: Vector2 = pos - BOARD_ORIGIN

	if relative.x < 0 or relative.y < 0:
		return

	var col: int = int(relative.x / CELL_SIZE)
	var row: int = int(relative.y / CELL_SIZE)

	if row >= BOARD_SIZE or col >= BOARD_SIZE:
		return

	var square: Vector2i = _screen_cell_to_square(row, col)

# 手札のカードを選択している場合、空きマスへの召喚を試みる
	if selected_hand_index >= 0:
		if pieces.has(square):
			print("駒があるマスには召喚できません。")
			return

		summon_piece(square)
		return
	
	# 選択中の駒で壁の破壊を試みる
	if pieces.has(square):
		if pieces[square].get("category", "") == "壁":
			try_destroy_wall(selected_square, square)
			return
	# 自分の駒を選択
	if selected_square.x == -1:
		if pieces.has(square):
			if pieces[square]["owner"] == current_player:
				if pieces[square].get("category","") == "壁":
					print("壁自体は移動できません。")
					return
				
				selected_square = square
				var selected_piece: Dictionary = pieces[square]
				var selected_trap_effect := TrapRules.get_effect_id(selected_piece)
				if TrapRules.is_special_effect(selected_trap_effect):
					print("選択中の%sはFキーで起動できます（起動コスト%d）。" % [str(selected_piece.get("name", "罠")), int(selected_piece.get("activation_cost", 1))])
				if AttackRules.is_archer(selected_piece):
					print("弓手／成弓はAキーで正面2マス先の敵駒を攻撃できます（攻撃コスト%d）。" % int(selected_piece.get("attack_cost", 1)))
				queue_redraw()
		return

	# 選択解除
	if square == selected_square:
		selected_square = Vector2i(-1, -1)
		queue_redraw()
		return

	# 自分の別の駒を選択
	if pieces.has(square):
		if pieces[square]["owner"] == current_player:
			selected_square = square
			queue_redraw()
			return

# この手番ですでに移動している場合、2回目の移動はできない
	if has_moved_this_turn:
		print("この手番ではすでに移動しています。")
		selected_square = Vector2i(-1, -1)
		queue_redraw()
		return
	
	# 移動可能なマスか確認する
	if not can_move(selected_square, square):
		print("そのマスには移動できません。")
		return
	
	# 移動コストを支払う
	if not spend_cost(current_player, 1):
		print("移動コストが不足しています。")
		return
	
	var move_from: Vector2i = selected_square
	var move_to: Vector2i = square

	if P2PNetwork.is_p2p_match and not _is_remote_action:
		_send_p2p_action({
			"action": "move",
			"from": [move_from.x, move_from.y],
			"to": [move_to.x, move_to.y]
		})

	var moving_piece: Dictionary = pieces[move_from].duplicate(true)
	var triggered_traps: Array[Vector2i] = _get_traps_triggered_by_move(
		move_from,
		move_to,
		moving_piece
	)

	# 罠を順番に処理する。伏兵・石落としで選択が必要な場合はここで一時停止する。
	if _process_traps_before_move(
		move_from,
		move_to,
		moving_piece,
		triggered_traps,
		0
	):
		return

	_complete_piece_move(move_from, move_to, moving_piece)


# ==================================================
# 画面共有テスト用メソッド群
# ==================================================

func _side_label(player: int) -> String:
	return "先手" if player == 0 else "後手"



func _is_board_rotated() -> bool:
	if P2PNetwork.is_p2p_match:
		return P2PNetwork.local_player_id == 1
	if is_cpu_match:
		return human_player_id == 1
	return shared_test_mode and local_test_player == 1


# 表示上の行・列から、ゲーム内部の論理座標（段x・筋y）へ変換する。

func _screen_cell_to_square(row: int, col: int) -> Vector2i:
	if _is_board_rotated():
		return Vector2i(BOARD_SIZE - row, col + 1)
	return Vector2i(row + 1, BOARD_SIZE - col)


# 領地マス（2五・8五）を視覚的に示す。

func _guest_test_player() -> int:
	return 1 - local_test_player



func _create_side_selection_overlay(preferred_self_deck_id: String) -> void:
	# デッキと担当陣営の両方を決めてから対局を初期化する。
	side_selection_layer = CanvasLayer.new()
	side_selection_layer.layer = 100
	add_child(side_selection_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.035, 0.06, 0.96)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	side_selection_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 450)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 11)
	margin.add_child(layout)

	var title := Label.new()
	title.text = "使用デッキと担当陣営を選択"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	layout.add_child(title)
	var explanation := Label.new()
	explanation.text = "自分と通話相手に使うデッキを選び、その後、自分が先手か後手かを選択してください。"
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(explanation)

	self_deck_selector = _make_shared_deck_selector_row(layout, "自分のデッキ", preferred_self_deck_id)
	var ids: Array[String] = DeckLibrary.ordered_deck_ids(deck_library)
	var preferred_opponent_id := "deck_2" if ids.has("deck_2") else preferred_self_deck_id
	opponent_deck_selector = _make_shared_deck_selector_row(layout, "相手のデッキ", preferred_opponent_id)

	deck_selection_status_label = Label.new()
	deck_selection_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	deck_selection_status_label.add_theme_font_size_override("font_size", 12)
	layout.add_child(deck_selection_status_label)

	var sente_button := Button.new()
	sente_button.text = "自分が先手で遊ぶ"
	sente_button.custom_minimum_size = Vector2(0, 44)
	sente_button.pressed.connect(_on_local_side_selected.bind(0))
	layout.add_child(sente_button)
	side_choice_buttons.append(sente_button)

	var gote_button := Button.new()
	gote_button.text = "自分が後手で遊ぶ"
	gote_button.custom_minimum_size = Vector2(0, 44)
	gote_button.pressed.connect(_on_local_side_selected.bind(1))
	layout.add_child(gote_button)
	side_choice_buttons.append(gote_button)
	_on_shared_deck_selection_changed(0)



func _make_shared_deck_selector_row(parent: VBoxContainer, label_text: String, preferred_id: String) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(95, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var selector := OptionButton.new()
	selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for deck_id in DeckLibrary.ordered_deck_ids(deck_library):
		var profile: Dictionary = deck_library[deck_id]
		selector.add_item(str(profile.get("name", deck_id)))
		selector.set_item_metadata(selector.item_count - 1, deck_id)
	selector.item_selected.connect(_on_shared_deck_selection_changed)
	row.add_child(selector)
	var selected_index := 0
	for i in range(selector.item_count):
		if str(selector.get_item_metadata(i)) == preferred_id:
			selected_index = i
			break
	if selector.item_count > 0:
		selector.select(selected_index)
	return selector



func _selected_shared_deck_id(selector: OptionButton) -> String:
	if selector == null or selector.item_count <= 0 or selector.selected < 0:
		return ""
	return str(selector.get_item_metadata(selector.selected))



func _on_shared_deck_selection_changed(_index: int) -> void:
	if self_deck_selector == null or opponent_deck_selector == null or deck_selection_status_label == null:
		return
	var messages := PackedStringArray()
	var all_valid := true
	var selected := [self_deck_selector, opponent_deck_selector]
	for i in range(selected.size()):
		var deck_id := _selected_shared_deck_id(selected[i])
		var side_label := "自分" if i == 0 else "相手"
		if deck_id.is_empty() or not deck_library.has(deck_id):
			all_valid = false
			messages.append("%sのデッキを選択してください。" % side_label)
			continue
		var profile: Dictionary = deck_library[deck_id]
		var validation: Dictionary = DeckLibrary.validate_playable_profile(profile)
		if bool(validation.get("valid", false)):
			messages.append("%s：「%s」使用可能" % [side_label, str(profile.get("name", deck_id))])
		else:
			all_valid = false
			var errors := PackedStringArray()
			for error_message in validation.get("errors", []):
				errors.append(str(error_message))
			messages.append("%s：「%s」%s" % [side_label, str(profile.get("name", deck_id)), "／".join(errors)])
	deck_selection_status_label.text = "\n".join(messages)
	for button in side_choice_buttons:
		button.disabled = not all_valid



func _on_local_side_selected(player: int) -> void:
	var self_id := _selected_shared_deck_id(self_deck_selector)
	var opponent_id := _selected_shared_deck_id(opponent_deck_selector)
	if self_id.is_empty() or opponent_id.is_empty():
		return
	var self_profile: Dictionary = deck_library.get(self_id, {})
	var opponent_profile: Dictionary = deck_library.get(opponent_id, {})
	var self_validation: Dictionary = DeckLibrary.validate_playable_profile(self_profile)
	var opponent_validation: Dictionary = DeckLibrary.validate_playable_profile(opponent_profile)
	if not bool(self_validation.get("valid", false)) or not bool(opponent_validation.get("valid", false)):
		_on_shared_deck_selection_changed(0)
		return

	local_test_player = clampi(player, 0, 1)
	var player_profiles: Array = [{}, {}]
	if local_test_player == 0:
		player_profiles[0] = self_profile.duplicate(true)
		player_profiles[1] = opponent_profile.duplicate(true)
	else:
		player_profiles[0] = opponent_profile.duplicate(true)
		player_profiles[1] = self_profile.duplicate(true)
	_initialize_match_from_profiles(player_profiles)
	side_selection_complete = true
	if is_instance_valid(side_selection_layer):
		side_selection_layer.queue_free()
	side_selection_layer = null
	print("画面共有テスト：あなたは%sです。自分のデッキ：%s／相手のデッキ：%s" % [
		_side_label(local_test_player), str(self_profile.get("name", self_id)), str(opponent_profile.get("name", opponent_id))
	])
	_print_local_hand_and_cost("初期手札")
	queue_redraw()


# 色は担当陣営ではなく、ゲーム上の陣営に固定する。
# 先手の自陣（段七～九）は常に薄い青、後手の自陣（段一～三）は常に薄い赤。
# そのため、画面共有テストで担当陣営を切り替えても色の割り当ては入れ替わらない。

func _print_local_hand_and_cost(reason: String) -> void:
	if not shared_test_mode:
		return

	print("")
	print("========== あなた（%s）：%s ==========" % [_side_label(local_test_player), reason])
	print("【手札 %d/5】" % hands[local_test_player].size())
	if hands[local_test_player].is_empty():
		print("手札はありません。")
	else:
		for i in range(hands[local_test_player].size()):
			var card: Dictionary = hands[local_test_player][i]
			print(
				"%d: %s（召喚コスト%d／デッキコスト%d）"
				% [
					i + 1,
					str(card.get("name", "?")),
					int(card.get("cost", 0)),
					int(card.get("deckcost", 0))
				]
			)
	print("【コスト】現在コスト%d／備蓄%d" % [costs[local_test_player], reserves[local_test_player]])
	print("手札選択：数字キー1～9、0は10枚目。破棄は同じ番号を2回入力。")
	print("================================================")


# F2で表示するのは、選択したローカル側の成デッキだけ。
# 手札・コストはF2には含めず、ドロー時の出力を使う。

func _print_local_promotion_deck() -> void:
	if not shared_test_mode:
		return

	print("")
	print("========== あなた（%s）の成デッキ ==========" % _side_label(local_test_player))
	if promotion_decks[local_test_player].is_empty():
		print("成デッキはありません。")
	else:
		for i in range(promotion_decks[local_test_player].size()):
			var promotion_card: Dictionary = promotion_decks[local_test_player][i]
			print("%d: %s" % [i + 1, str(promotion_card.get("name", "?"))])
	print("F2：自分の成デッキを再表示。")
	print("============================================")



func _hand_number_from_key(keycode: Key) -> int:
	match keycode:
		KEY_1, KEY_KP_1:
			return 1
		KEY_2, KEY_KP_2:
			return 2
		KEY_3, KEY_KP_3:
			return 3
		KEY_4, KEY_KP_4:
			return 4
		KEY_5, KEY_KP_5:
			return 5
		KEY_6, KEY_KP_6:
			return 6
		KEY_7, KEY_KP_7:
			return 7
		KEY_8, KEY_KP_8:
			return 8
		KEY_9, KEY_KP_9:
			return 9
		KEY_0, KEY_KP_0:
			return 10
		_:
			return 0



func _select_current_hand_by_number(hand_number: int) -> void:
	var hand_index: int = hand_number - 1
	var current_hand: Array = hands[current_player]

	if hand_index < 0 or hand_index >= current_hand.size():
		print("手札番号%dにカードがありません。" % hand_number)
		if discard_mode:
			pending_discard_hand_number = 0
		return

	if discard_mode:
		# 1回目は破棄候補を指定するだけ。2回目に同じ番号を入力すると破棄する。
		if pending_discard_hand_number != hand_number:
			pending_discard_hand_number = hand_number
			selected_hand_index = hand_index
			print(
				"手札番号%dを破棄候補にしました。確定するには同じ数字をもう一度入力してください。"
				% hand_number
			)
			queue_redraw()
			return

		if P2PNetwork.is_p2p_match and not _is_remote_action:
			_send_p2p_action({
				"action": "discard",
				"hand_index": hand_index
			})

		current_hand.remove_at(hand_index)
		selected_hand_index = -1
		pending_discard_hand_number = 0

		if current_player == local_test_player:
			print("あなたは手札番号%dを破棄しました。" % hand_number)
			_print_local_hand_and_cost("破棄後")
		else:
			print("通話相手が手札番号%dのカードを破棄しました。" % hand_number)

		if current_hand.size() <= 5:
			_complete_end_turn()
		else:
			print("手札が6枚以上あります。さらに破棄するカード番号を2回入力してください。")
			queue_redraw()
		return

	# 通常時は入力した番号のカードを選択／選択解除する。
	if selected_hand_index == hand_index:
		selected_hand_index = -1
		print("手札番号%dの選択を解除しました。" % hand_number)
	else:
		selected_hand_index = hand_index
		if current_player == local_test_player:
			# カード名は選択時にも自動表示しない。必要なときにF2で確認する。
			print("あなたは手札番号%dを選択しました。" % hand_number)
		else:
			print("通話相手の手札番号%dを選択しました。" % hand_number)

	selected_square = Vector2i(-1, -1)
	pending_wall_square = Vector2i(-1, -1)
	queue_redraw()


# ==================================================
# CPU対局関連の実行制御ロジック
# ==================================================

# CPUの手番行動を必要に応じて開始する
func _trigger_cpu_turn_if_needed() -> void:
	if not is_cpu_match or game_over:
		return

	# 特殊罠の対象選択待ちでCPUが罠所有者の場合は手番に関わらず自動選択する
	if pending_special_trap_waiting_for_target and pending_special_trap_owner == cpu_player_id:
		_handle_cpu_special_trap_selection()
		return

	if current_player != cpu_player_id:
		return
	if is_cpu_thinking:
		return

	is_cpu_thinking = true
	queue_redraw()
	_run_cpu_action_async()


# CPUの思考待機とアクション実行を行う非同期ルーチン
func _run_cpu_action_async() -> void:
	# 人間が盤面状況を視認できるよう少しのウェイトを設ける
	var delay := 0.55 if cpu_difficulty == "easy" else (0.65 if cpu_difficulty == "normal" else 0.75)
	await get_tree().create_timer(delay).timeout

	if game_over or current_player != cpu_player_id or cpu_player_instance == null:
		is_cpu_thinking = false
		queue_redraw()
		return

	var action: Dictionary = cpu_player_instance.decide_next_action()
	var action_type := str(action.get("action", "end_turn"))

	match action_type:
		"summon":
			var hand_idx: int = int(action.get("hand_index", -1))
			var target_sq: Vector2i = action.get("square")
			var pending_sq: Vector2i = action.get("pending_wall_square", Vector2i(-1, -1))
			selected_hand_index = hand_idx
			pending_wall_square = pending_sq
			summon_piece(target_sq)
			is_cpu_thinking = false
			queue_redraw()
			if not game_over and current_player == cpu_player_id:
				await get_tree().create_timer(0.35).timeout
				_trigger_cpu_turn_if_needed()

		"move":
			var from_sq: Vector2i = action.get("from")
			var to_sq: Vector2i = action.get("to")
			_execute_cpu_move(from_sq, to_sq)
			is_cpu_thinking = false
			queue_redraw()
			if not game_over and current_player == cpu_player_id:
				await get_tree().create_timer(0.35).timeout
				_trigger_cpu_turn_if_needed()

		"archer_attack":
			var archer_sq: Vector2i = action.get("square")
			_execute_cpu_archer_attack(archer_sq)
			is_cpu_thinking = false
			queue_redraw()
			if not game_over and current_player == cpu_player_id:
				await get_tree().create_timer(0.35).timeout
				_trigger_cpu_turn_if_needed()

		"activate_trap":
			var trap_sq: Vector2i = action.get("square")
			_execute_cpu_trap_activation(trap_sq)
			is_cpu_thinking = false
			queue_redraw()
			if not game_over and current_player == cpu_player_id:
				await get_tree().create_timer(0.35).timeout
				_trigger_cpu_turn_if_needed()

		"discard":
			var hand_idx: int = int(action.get("hand_index", 0))
			var cpu_hand: Array = hands[cpu_player_id]
			if hand_idx >= 0 and hand_idx < cpu_hand.size():
				var discarded_card: Dictionary = cpu_hand[hand_idx]
				graveyard.append(discarded_card)
				cpu_hand.remove_at(hand_idx)
				print("CPUがカード「%s」を破棄した" % str(discarded_card.get("name", "")))
				if cpu_hand.size() <= 5:
					discard_mode = false
					is_cpu_thinking = false
					_complete_end_turn()
				else:
					is_cpu_thinking = false
					queue_redraw()
					await get_tree().create_timer(0.3).timeout
					_trigger_cpu_turn_if_needed()
			else:
				is_cpu_thinking = false
				discard_mode = false
				_complete_end_turn()

		"end_turn", _:
			if hands[cpu_player_id].size() > 5:
				discard_mode = true
				is_cpu_thinking = false
				queue_redraw()
				await get_tree().create_timer(0.3).timeout
				_trigger_cpu_turn_if_needed()
			else:
				is_cpu_thinking = false
				_complete_end_turn()
				queue_redraw()


# CPUの駒移動を安全に実行する
func _execute_cpu_move(move_from: Vector2i, move_to: Vector2i) -> void:
	if not pieces.has(move_from):
		return
	# 召喚ターン移動制限や壁の捕獲禁止など正規の移動ルールを厳格に適用する
	if not can_move(move_from, move_to):
		push_warning("CPUの不正な移動要求をブロックした: %s -> %s" % [str(move_from), str(move_to)])
		return
	if not spend_cost(current_player, 1):
		return

	has_moved_this_turn = true
	var moving_piece: Dictionary = pieces[move_from].duplicate(true)
	var triggered_traps: Array[Vector2i] = _get_traps_triggered_by_move(
		move_from,
		move_to,
		moving_piece
	)

	if _process_traps_before_move(
		move_from,
		move_to,
		moving_piece,
		triggered_traps,
		0
	):
		return

	_complete_piece_move(move_from, move_to, moving_piece)


# CPUの弓手・成弓による遠隔攻撃を実行する
func _execute_cpu_archer_attack(archer_sq: Vector2i) -> void:
	if not pieces.has(archer_sq):
		return
	var archer: Dictionary = pieces[archer_sq]
	if int(archer.get("owner", -1)) != current_player:
		return
	if not AttackRules.is_archer(archer):
		return
	if has_moved_this_turn:
		return

	var attack_cost := int(archer.get("attack_cost", 1))
	if not spend_cost(current_player, attack_cost):
		return

	var target_square := _get_archer_attack_target_square(archer_sq)
	if target_square.x < 1 or not pieces.has(target_square):
		return
	var target_piece: Dictionary = pieces[target_square]
	if int(target_piece.get("owner", -1)) != 1 - current_player:
		return

	has_moved_this_turn = true
	_send_enemy_piece_to_graveyard(target_square, current_player, attack_cost)


# CPUの特殊罠（伏兵・石落とし）の手動起動を実行する
func _execute_cpu_trap_activation(trap_sq: Vector2i) -> void:
	if not pieces.has(trap_sq):
		return
	var trap_piece: Dictionary = pieces[trap_sq]
	if str(trap_piece.get("category", "")) != "罠":
		return
	if int(trap_piece.get("owner", -1)) != current_player:
		return
	var effect_id := _get_trap_effect_id(trap_piece)
	if not _is_special_trap_effect(effect_id):
		return
	if has_moved_this_turn:
		return

	var act_cost := int(trap_piece.get("activation_cost", 1))
	if not spend_cost(current_player, act_cost):
		return

	has_moved_this_turn = true
	var no_traps: Array[Vector2i] = []
	_begin_special_trap_activation(
		trap_sq,
		trap_piece,
		false,
		Vector2i(-1, -1),
		Vector2i(-1, -1),
		{},
		no_traps,
		0
	)
	if pending_special_trap_waiting_for_target:
		_handle_cpu_special_trap_selection()


# 成り確認発生時にCPUが最適な成駒を自動選択する
func _handle_cpu_promotion_decision() -> void:
	if pending_promotion_square == Vector2i(-1, -1):
		return

	if not pending_promotion_card_names.is_empty():
		# 最も優先度の高い成駒を選択する（龍・馬・と金の順）
		var chosen: String = pending_promotion_card_names[0]
		for cand in pending_promotion_card_names:
			if cand in ["龍", "馬"]:
				chosen = cand
				break
		print("CPUが「%s」への成りを選択した" % chosen)
		_on_promotion_selected(chosen)
	else:
		_on_promotion_declined()


# 特殊罠（伏兵・石落とし）発動時にCPUが最も価値の高い敵駒を対象に選ぶ
func _handle_cpu_special_trap_selection() -> void:
	if pending_special_trap_candidates.is_empty():
		_finish_pending_special_trap(Vector2i(-1, -1))
		return

	var best_sq: Vector2i = pending_special_trap_candidates[0]
	var max_val: float = -1.0

	for sq in pending_special_trap_candidates:
		if pieces.has(sq):
			var p: Dictionary = pieces[sq]
			var piece_name: String = str(p.get("name", ""))
			var val: float = float(BoardEvaluator.PIECE_VALUES.get(piece_name, 10))
			if val > max_val:
				max_val = val
				best_sq = sq

	print("CPUが罠の対象としてマス (%d, %d) の駒を選択した" % [best_sq.x, best_sq.y])
	_finish_pending_special_trap(best_sq)
