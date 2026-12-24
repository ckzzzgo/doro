extends Panel

## 桌宠旁边那条聊天栏。
##
## extends 必须跟上节点的实际类型：这个节点是 Panel（原先是贴图 NinePatchRect），
## 写 extends Node 虽然能挂上（Panel 是 Node 的后代），但脚本里就用不了 visible
## 这类 Control 成员 —— 解析期就会报 Identifier not declared。

@export var chat_client: OpenAIChatClient
@export var context_manager: ContextManager
@export var line_edit: LineEdit
@export var send_btn: Button
@export var stop_btn: Button
@export var chat_dialog: Window

@onready var _window_manager = get_node_or_null("/root/WindowManager")

## 上一句发出去的话。撞上上下文上限时要用它重发一次。
var _last_sent: String = ""
## 一轮对话里只允许因为上下文超长重试一次，避免来回死循环。
var _retried_overflow: bool = false
## 溢出重试要等客户端这一轮收完再发，见 _on_finish。
var _pending_overflow_retry: bool = false
## 当前显示在对话框里的是报错而不是回复，不能写进聊天历史。
var _showing_error: bool = false
## 正在显示「她在想」的占位提示。
var _thinking_shown: bool = false

func _ready() -> void:
	chat_client.on_response.connect(_on_response)
	chat_client.on_finish.connect(_on_finish)
	chat_client.on_context_overflow.connect(_on_context_overflow)
	chat_client.on_api_error.connect(_on_api_error)
	chat_client.on_thinking.connect(_on_thinking)
	line_edit.gui_input.connect(_on_line_edit_gui_input)

## 把键盘焦点交给输入框，交之前先主动把主窗口拿到前台。
##
## 为什么需要这一步：主窗口开了 display/window/size/no_focus。不开的话，任务栏上会
## 冒出一个一直橙色高亮的 doro 按钮 —— 开机自启动时必现，而且事后清不掉（DeleteTab、
## hide/show、设 owner、FlashWindowEx(STOP)、强制激活，五种手段全试过，一个都不管用，
## 因为那个状态是窗口创建那一刻就打上的）。
##
## 代价是窗口不会再因为用户点击而自动获得键盘焦点，输入框打不了字。但
## WS_EX_NOACTIVATE 只挡「点击自动激活」，不挡程序主动激活，所以在用户明确要打字的
## 时刻要一次前台就行。
##
## 这不会让她出现在任务栏：任务栏可见性由扩展样式里的 WS_EX_NOACTIVATE 决定，
## 而那个样式一直都在，跟当前谁是前台窗口无关。
func focus_input() -> void:
	# 不能用 DisplayServer.window_move_to_foreground()：实测它对开了 no_focus 的
	# 主窗口不起作用，输入框照样打不了字。走 WindowManager 里的 Win32 调用。
	if _window_manager != null:
		_window_manager.FocusMainWindow()
	line_edit.grab_focus()

## 聊天栏已经开着、但焦点被别的程序拿走的情况（用户中间去点了浏览器再点回来）。
## 那时候光点输入框也拿不到焦点，得再要一次。
##
## 这里刻意不判断 line_edit.has_focus()：那是 Godot 内部的 UI 焦点，和 OS 的窗口
## 焦点是两码事。用户切去别的程序再回来，Godot 这边仍然认为输入框有焦点，
## 加了判断反而正好挡掉唯一真正需要要回焦点的那一次 —— 实测就是「切任何东西
## 回来都不能继续打字」。
## SetForegroundWindow 对已经是前台的窗口是空操作，每次点都要一遍没有代价。
func _on_line_edit_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		focus_input()

func _on_send_button_pressed():
	if send_text(line_edit.get_text()):
		line_edit.clear()

## 发送一句话。返回是否真的发出去了。
##
## 抽成公开方法是因为现在有两个输入入口：桌宠旁边这条聊天栏，和 DORO 窗口底部那条。
## 配置检查、上下文、溢出重试、头顶气泡这一整套只该有一份实现 —— 两个入口共用同一条
## 路，行为才不会分叉（比如一边会检查缺 key、另一边不会）。
##
## 输入框由调用方自己清：聊天栏发完清自己的，DORO 窗发完清它自己的。
func send_text(text: String) -> bool:
	if text.strip_edges().is_empty():
		return false

	# 配置不全时不要去连接：否则只会得到一句笼统的"无法连接API"，新用户根本
	# 不知道是自己没填 API Key。这里让 Doro 自己说缺什么、去哪填。
	# 刻意不清空输入框，用户填好设置后可以直接再点发送。
	var hint := _chat_config_hint()
	if not hint.is_empty():
		# 刻意不清输入框：用户填好设置后可以直接再点发送
		# 标记成「这不是 Doro 说的话」。这条路径不会发请求、on_finish 也不会来，
		# 所以眼下不会被写进历史；但把标记漏在这里，等于依赖「后面没人触发 on_finish」
		# 这个巧合，一旦有人加了别的收尾路径，「你还没给我钥匙呢」就会变成她的上一句
		# 发回给模型。
		_showing_error = true
		chat_dialog.clear_text()
		_on_response(hint)
		return false

	if chat_client.chat(text, context_manager.get_context()):
		_last_sent = text
		_retried_overflow = false
		_showing_error = false
		_thinking_shown = false
		context_manager.add_context(ContextManager.ROLE_USER, text)
		# 立刻刷一次 DORO 窗口：不刷的话自己发的那句要等她回完才出现，
		# 开着窗口时看起来就像「没同步进去」。
		_history_window().refresh_if_open()
		chat_dialog.clear_text()
		send_btn.visible = false
		stop_btn.visible = true
		return true

	chat_dialog.clear_text()
	_showing_error = true
	_on_response("错误：无法连接API")
	return false
	
func _on_stop_button_pressed():
	chat_client.cancel()
	
func _on_response(data: String):
	# 推理模型会先想一会儿再开口。真内容一来就把「在想」的占位换掉。
	if _thinking_shown:
		_thinking_shown = false
		chat_dialog.clear_text()
	chat_dialog.show()
	chat_dialog.append_text(data)
	
## 溢出重试用的上下文：send_text 已经把最后这句话写进历史，而 chat() 会把 message
## 作为新的 user 消息追加在末尾 —— 不把历史里那条去掉，模型会看到同一句话连说两遍。
static func _context_for_retry(history: Array) -> Array:
	var ctx := history.duplicate(true)
	if not ctx.is_empty() and ctx.back() is Dictionary \
			and StringName(ctx.back().get("role", "")) == ContextManager.ROLE_USER:
		ctx.pop_back()
	return ctx

func _on_finish():
	# 溢出重试放在这里发：溢出信号是在解析途中发出来的，那时客户端还处于
	# _processing 状态，立刻再调 chat() 会被直接拒掉。必须等这一轮收完。
	if _pending_overflow_retry:
		_pending_overflow_retry = false
		if chat_client.chat(_last_sent, _context_for_retry(context_manager.get_context())):
			return
		_showing_error = true
		chat_dialog.clear_text()
		_on_response("诶……我有点想不起来前面聊了啥。")

	var response_text = chat_dialog.get_text()
	# 连接失败等异常路径下对话内容可能是错误提示，不应作为助手回复写入历史。
	if not response_text.is_empty() and not _showing_error:
		context_manager.add_context(ContextManager.ROLE_ASSISTANT, response_text)
	send_btn.visible = true
	stop_btn.visible = false
	_history_window().refresh_if_open()

func _on_line_edit_text_submitted(_new_text: String):
	_on_send_button_pressed()

## 聊天配置缺项检查。返回一句以 Doro 口吻写的提示；配置齐全时返回空串。
## API Key 属于每个用户自己的凭据，不随安装包分发，所以新装的用户必定先撞到这一条。
func _chat_config_hint() -> String:
	if String(chat_client.get_api_key()).strip_edges().is_empty():
		return "人，你还没给我钥匙呢……\n\n用聊天框左边的返回按钮回到工具栏，点「设置」→「聊天」，把 API Key 填进去，我就能说话了。"
	if String(chat_client.get_url()).strip_edges().is_empty():
		return "人，我不知道该去哪儿找我的脑子……\n\n「设置」→「聊天」里的接口地址还是空的。"
	if String(chat_client.get_model()).strip_edges().is_empty():
		return "人，「设置」→「聊天」里的模型名还没填，我不知道该用哪个脑子。"
	return ""


## 聊得太久、超出模型上下文上限时的处理。
##
## 刻意不做「主动按条数裁剪」：现在的模型上下文都很大，正常聊天很难撞到上限，
## 为此在界面上加个「最大上下文数量」让用户去猜该填多少，代价大于收益。这里改成
## 真撞上了才处理 —— 丢掉最旧的一半历史，静默重发刚才那句话。顺利的话用户完全
## 察觉不到，只是这一句回得慢一点。
##
## 系统 prompt 不在这份历史里（客户端每次单独拼在最前面），所以裁剪不会让她失忆到
## 忘记自己是谁。
func _on_context_overflow(_message: String) -> void:
	if _retried_overflow or _last_sent.is_empty():
		# 裁掉一半还是超，说明单轮内容本身就太长了，这时候得让用户自己动手
		_showing_error = true
		chat_dialog.clear_text()
		_on_response("诶……我们聊得太多了，我脑袋装不下啦。点一下聊天栏那个「重新开始」，咱们从头聊？")
		return

	_retried_overflow = true
	context_manager.drop_oldest_half()
	_pending_overflow_retry = true

## 其它接口错误：显示出来，但标记成「这不是 Doro 说的话」，别写进聊天历史 ——
## 否则「API Key 无效」这类句子会被当成她的上一句发回给模型。
func _on_api_error(message: String) -> void:
	_showing_error = true
	_on_response(message)


## 推理模型（deepseek-v4-flash 这类）会先输出一段思考再给答案，那段思考往往是英文的
## 自言自语，不该当成 Doro 说的话显示出来。但也不能什么都不显示 —— 思考可能持续好几秒，
## 屏幕上一片空白看起来就像卡死了（这正是「发完消息没反应」的一部分原因：
## on_thinking 以前压根没有任何人接收）。所以放一句占位，等真内容到了再换掉。
func _on_thinking(_content: String) -> void:
	if _thinking_shown or _showing_error:
		return
	_thinking_shown = true
	chat_dialog.show()
	chat_dialog.append_text("（她好像在想什么……）")


## 聊天记录窗口。气泡只显示最新一句，要回看得开这个。
func _history_window():
	return get_node("/root/Node2D/GUI/ChatHistory")

## 是不是「因为 DORO 窗口开着」才把自己藏起来的。
##
## 这个标记不能省。之前 _process 里写的是「只要 DORO 窗没开且自己不可见就恢复显示」，
## 结果分不清两种隐藏：一种是为 DORO 窗让位，另一种是用户按了「返回」回到工具栏。
## 后者会在按下的下一帧被强行恢复 —— 表现就是返回键失灵。
var _hidden_for_history: bool = false

## 打开 DORO 窗口时这条聊天栏让位：那边已经有自己的输入框，两条输入栏同时摆着
## 只会让人犹豫该往哪打字。关掉窗口它自己会回来（见 _process）。
func _on_chat_window_button_pressed():
	var win = _history_window()
	win.toggle()
	if win.visible:
		visible = false
		_hidden_for_history = true
	else:
		visible = true
		_hidden_for_history = false

func _process(_delta: float) -> void:
	# DORO 窗口可能被它自己的关闭按钮关掉，那时要把聊天栏放回来。
	# 用轮询而不是接信号：Window 没有「可见性变了」这个信号，
	# visibility_changed 只在 Control 上有。
	#
	# 只恢复「我们自己为让位而藏起来的」那一种，别的隐藏原因一律不碰。
	if not _hidden_for_history:
		return
	var win = _history_window()
	if win and not win.visible:
		_hidden_for_history = false
		if get_parent().visible:
			visible = true
