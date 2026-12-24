extends Node
class_name ResponseParser

var _cache: String = ""
var _json: JSON = JSON.new()

signal on_response(content: String)
signal on_thinking(content: String)
signal on_finish
signal on_error(message: String)

## 非流式响应：整段 body 攒齐后由客户端一次调进来。
## 这里不再发 on_finish —— 收尾统一由 OpenAIChatClient._on_process_response_finished 负责，
## 否则它会经由 on_finish 递归回自己、把 on_finish 发两遍。
func process(response: String):
	var body := response.strip_edges()
	if body.begins_with("data:"):
		body = body.substr("data:".length()).strip_edges()

	if _json.parse(body) == OK:
		var data = _json.get_data()
		if data is Dictionary:
			_handle_data(data)

func process_stream(response: String):
	# 缓存必须拼在【前面】。_cache 存的是上一块数据末尾还没等到换行符的残行，
	# 它在字节流里位于新数据之前。原来写的是 response += _cache，等于把残片接到了
	# 后面 —— 一行 JSON 被 TCP 切成两半时不但拼不回来，残片还会在错误的位置被当成
	# 独立一行去解析，结果是内容既丢字又乱序。实测（假接口故意在行中间切包）：
	#   期望「人你好呀，今天有哦润吉吃吗？」
	#   实得「人呀今天，哦润吉有吗吃」
	response = _cache + response
	_cache = ""

	var lines := response.split("\n")
	# 最后一段后面没有换行符，说明这一行可能被 TCP 截断了：先不处理，原样留到下一块。
	var tail: String = lines[lines.size() - 1]
	lines.remove_at(lines.size() - 1)

	for raw in lines:
		if _process_sse_line(raw):
			_cache = ""
			return

	var trimmed := tail.strip_edges()
	if trimmed.is_empty():
		return
	# 残缺的 "d" / "da" / "data" / "data:" 前缀：下一块接着拼。
	if trimmed.length() < "data:".length() and "data:".begins_with(trimmed):
		_cache = tail
		return
	var tail_payload := ""
	if trimmed.begins_with("data:"):
		tail_payload = trimmed.substr("data:".length()).strip_edges()
	elif trimmed.begins_with("{"):
		# 裸 JSON（HTTP 4xx/5xx 的错误体，或服务端没按 SSE 包装的整段响应）。
		tail_payload = trimmed
	else:
		# 完整但没有换行的注释行 / 事件字段（如 ": keep-alive"）：直接丢掉。
		# 不能缓存，否则会和下一块拼成 ": keep-alivedata: {...}" 把下一行一起毒掉。
		return

	if tail_payload == "[DONE]" or _json.parse(tail_payload) == OK:
		_process_sse_line(tail)
	else:
		# 看起来是被截断的 JSON 半行，等下一块补齐。
		_cache = tail


## 处理一行完整的 SSE 文本。返回 true 表示这条流已经结束（收到 [DONE] 或 finish_reason）。
func _process_sse_line(raw: String) -> bool:
	var line := raw.strip_edges()
	if line.is_empty():
		return false
	var payload := ""
	if line.begins_with("data:"):
		payload = line.substr("data:".length()).strip_edges()
	elif line.begins_with("{"):
		# 接口在 HTTP 4xx/5xx 时经常直接返回一段 JSON 错误体，并不是 SSE 格式。
		payload = line
	else:
		# SSE 注释（": keep-alive"、OpenRouter 的 ": OPENROUTER PROCESSING"）以及
		# event: / id: / retry: 等字段都和回复内容无关，直接跳过。
		# 以前这类行解析失败会被当成残片缓存，一行注释就能把后面整条回复吞光。
		return false

	if payload == "[DONE]":
		on_finish.emit()
		return true

	if _json.parse(payload) != OK:
		# 完整的一行却解析不了：丢掉这一行，不能让一行坏数据卡死后面所有内容。
		return false

	var data = _json.get_data()
	if data is Dictionary:
		return _handle_data(data)
	return false


## 解析一个 JSON 对象，分发内容并返回这条流是否应当结束。
func _handle_data(data: Dictionary) -> bool:
	if data.has("error"):
		_emit_error(data.error)

	if data.has("choices") and data.choices.size() > 0:
		var choice = data.choices[0]
		if choice is Dictionary:
			# 先发这一片带的内容，再看 finish_reason：有些服务商把最后一段文本和
			# finish_reason 放在同一个 chunk 里，原来的顺序会直接把那段文本丢掉。
			if choice.get("delta") is Dictionary:
				_emit_delta(choice.delta)
			if choice.get("message") is Dictionary:
				_emit_delta(choice.message)
			var finish_reason = choice.get("finish_reason")
			if finish_reason != null and str(finish_reason) != "":
				on_finish.emit()
				return true
	return false


## 错误对象多数是 {"message": "..."}，也有的服务商直接给字符串。
func _emit_error(error) -> void:
	if error is Dictionary:
		on_error.emit(str(error.get("message", error)))
	elif error != null:
		on_error.emit(str(error))


func clear_cache():
	_cache = ""


## 把一个 delta / message 里的内容分发到对应的信号。
##
## 这里必须按【值】判空，不能按键是否存在判 —— 推理模型（deepseek-v4-flash 这类）
## 每一片都同时带着 content 和 reasoning_content 两个键，只不过其中一个是 null：
##
##   "delta": {"content": null, "reasoning_content": "Okay"}
##   "delta": {"content": "汪汪", "reasoning_content": null}
##
## 原来的写法是 elif choice.delta.has("reasoning_content")，而 has() 只看键在不在。
## 于是这个分支永远命中，所有内容都被当成「思考过程」发到 on_thinking，
## 真正的回复一个字都到不了 on_response —— 表现就是发完消息毫无反应。
##
## 另外用 if 而不是 elif：一片里两样都有值时，两样都该发出去。
func _emit_delta(d: Dictionary) -> void:
	var reasoning = d.get("reasoning_content")
	if reasoning is String and not reasoning.is_empty():
		on_thinking.emit(reasoning)

	var content = d.get("content")
	if content is String and not content.is_empty():
		on_response.emit(content)
