extends BaseChatClient
class_name OpenAIChatClient

var _chat_http: HTTPClient = HTTPClient.new()
var _response_parser: ResponseParser = ResponseParser.new()
var _last_http_status: int = 0

var _temperature_enable: bool = false
var _max_token_enable: bool = false

## 接口回报「上下文超长」时发这个，而不是把报错当成回复显示出来。
## 接收方（chatbar）会丢掉一半历史再重试一次。
signal on_context_overflow(message: String)

## 接口报的其它错误（Key 无效、模型名写错等）。原先这些错误走的是 on_response，
## 上层分不清收到的是回复还是报错，结果把报错也当成 Doro 的话写进了聊天历史。
signal on_api_error(message: String)

# 非阻塞连接状态：_connecting 为 true 时，连接在 _process 中推进；
# 连接成功后立即发送缓存的待发消息/上下文，全程不阻塞主线程。
var _connecting: bool = false
var _connect_start_time: float = 0.0
var _pending_message: String = ""
var _pending_context: Array = []

## 连上之后多久没收到任何新数据就判超时（秒）。流式回复每来一片都会刷新计时，
## 所以正常但很慢的生成不会被误杀；只有服务端彻底不吭声才会断开。
## 原来只给连接阶段设了时限，连上后服务端挂住时 _processing 永远是 true，
## 界面停在「（她好像在想什么……）」，只能靠用户点停止。
@export var _read_timeout: float = 30.0
var _last_data_time: float = 0.0

## 流式响应按字节收、只解码完整的 UTF-8 字符：中文一个字 3 个字节，TCP 切包
## 落在字中间时直接 get_string_from_utf8() 会出替换符或丢字，末尾不完整的
## 1~3 个字节要留到下一块再拼。
var _body_bytes: PackedByteArray = PackedByteArray()
## 非流式响应要等整段 body 收齐再解析，不能按 chunk 一段段喂给 JSON 解析器。
var _non_stream_body: String = ""

func _ready() -> void:
	_response_parser.on_thinking.connect(_emit_on_thinking)
	_response_parser.on_response.connect(_emit_on_response)
	_response_parser.on_error.connect(_on_parser_error)
	_response_parser.on_finish.connect(_on_process_response_finished)

func _disconnect():
	_chat_http.close()
	_connected = false
	_connecting = false

func chat(message: String, context: Array[Dictionary] = []):
	if _processing or _connecting:
		return false

	var err = _chat_http.connect_to_host(_url, _port, _tls_options_for(_url, _port))
	if err != OK:
		_connected = false
		_processing = false
		return false

	# 非阻塞：记录待发消息，连接成功后由 _process 自动发送。
	_connecting = true
	_connect_start_time = Time.get_ticks_msec() / 1000.0
	_pending_message = message
	_pending_context = context
	return true

## 决定这次连接是否走 TLS。
##
## Godot 的 HTTPClient 只有显式传入 tls_options 才会加密，光把地址写成 https://
## 是不会走 TLS 的 —— 而 _send() 的请求头里带着 Authorization: Bearer <api_key>，
## 不加密就等于把 key 明文发上网。
##
## 判定保持保守：只有 https:// 或 443 端口才启用 TLS。默认配置指向本机 Ollama
## （http://127.0.0.1），对它强制 TLS 会直接连不上，所以 http:// 一律保持明文。
func _tls_options_for(url: String, port: int) -> TLSOptions:
	var lower := url.to_lower()
	if lower.begins_with("http://"):
		_warn_if_key_exposed(url)
		return null
	if lower.begins_with("https://") or port == 443:
		return TLSOptions.client()
	_warn_if_key_exposed(url)
	return null

## 明文连接 + 非本机地址 + 配了 key，才提示：这种组合下 key 会明文出网。
## 只提示一次：chat() 每发一条消息都会走到这里，否则会刷满日志。
var _warned_plaintext_for: String = ""

func _warn_if_key_exposed(url: String) -> void:
	if _api_key.is_empty():
		return
	if _warned_plaintext_for == url:
		return
	var host := url.to_lower().trim_prefix("http://").trim_prefix("https://")
	if host.begins_with("127.0.0.1") or host.begins_with("localhost") or host.begins_with("[::1]"):
		return
	_warned_plaintext_for = url
	push_warning(
		"聊天接口使用明文连接（%s），API key 会以明文发送。若目标支持 HTTPS，请把地址改为 https:// 或把端口设为 443。" % url
	)

func cancel():
	_processing = false
	_connecting = false
	_response_parser.clear_cache()
	_disconnect()
	_on_process_response_finished()

func _send(api: String, message, context: Array[Dictionary] = []):
	if _processing:
		return false
		
	if !_connected:
		return false
		
	_processing = true
	_last_http_status = -1
	_body_bytes = PackedByteArray()
	_non_stream_body = ""
	_response_parser.clear_cache()
		
	var data = {
		"model": _model_name,
		"messages": [
			{
			  "role": "system",
			  "content": _prompt,
			}
		],
		"stream": _stream,
	}

	# thinking 不是 OpenAI 兼容接口的标准字段，多数官方接口（DeepSeek 等）遇到未知
	# 顶层参数会直接返回 400。这里与下面的 temperature / max_tokens 保持一致：
	# 只在真正开启时才带上，关闭时干脆不发这个字段。
	if _thinking:
		data["thinking"] = {"type": "enabled"}

	if _temperature_enable:
		data["temperature"] = _temperature
	
	if _max_token_enable:
		data["max_tokens"] = _max_token
	
	data["messages"].append_array(context)
	data["messages"].append({"role": "user", "content": message})
	
	var request_error := _chat_http.request(
		HTTPClient.METHOD_POST, 
		api, 
		[
			"Content-Type: application/json",
			"Authorization: Bearer {0}".format([_api_key]),
		], 
		JSON.stringify(data)
	)
	if request_error != OK:
		# 请求没发出去：原来这里不看返回值，_processing 会永远停在 true，
		# 之后每次 chat() 都被挡回去，界面一直卡在「在想」。
		push_warning("聊天请求发送失败（错误码 %d）" % request_error)
		on_api_error.emit("错误：请求没能发出去（错误码 %d）" % request_error)
		_on_process_response_finished()
		return false
	_last_data_time = _now()
	
	return true
	
func _process(delta: float) -> void:
	# 连接推进阶段：不阻塞主线程，按帧轮询连接状态，超时或失败时通知 UI。
	if _connecting:
		_chat_http.poll()
		var status = _chat_http.get_status()
		var elapsed = _now() - _connect_start_time
		
		if status == HTTPClient.STATUS_CONNECTED:
			_connecting = false
			_connected = true
			_send(_route, _pending_message, _pending_context)
		elif elapsed >= _connect_timeout or status == HTTPClient.STATUS_CONNECTION_ERROR or status == HTTPClient.STATUS_CANT_CONNECT:
			print("[DORO] chat connect failed (timeout=%s status=%s)" % [str(elapsed >= _connect_timeout), str(status)])
			_connecting = false
			_connected = false
			_processing = false
			_response_parser.clear_cache()
			_disconnect()
			# 走 on_api_error 而不是 on_response：chatbar 收到前者会把这条标成「错误」
			# 不写进聊天历史，否则「错误：无法连接API」会被当成 Doro 的上一句话发回给模型。
			on_api_error.emit("错误：无法连接API")
			on_finish.emit()
		return

	if _connected and _processing:
		_chat_http.poll()
		var http_status = _chat_http.get_status()
		if _chat_http.has_response() and http_status == HTTPClient.STATUS_BODY:
			var chunk = _chat_http.read_response_body_chunk()
			if chunk.size() > 0:
				_last_data_time = _now()
				_body_bytes.append_array(chunk)
				var response := _drain_complete_utf8()
				if not response.is_empty():
					if _stream:
						_response_parser.process_stream(response)
					else:
						_non_stream_body += response
		# 解析器可能已经在这片数据里收到 [DONE] / finish_reason 并结束了本轮。
		if not _processing:
			return
		
		if http_status != HTTPClient.STATUS_BODY and _last_http_status == HTTPClient.STATUS_BODY:
			_on_process_response_finished()
			return
		if http_status == HTTPClient.STATUS_DISCONNECTED or http_status == HTTPClient.STATUS_CANT_CONNECT \
				or http_status == HTTPClient.STATUS_CANT_RESOLVE or http_status == HTTPClient.STATUS_CONNECTION_ERROR \
				or http_status == HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			# 还没读到任何 body 连接就断了：原来这种状态会一直卡在 _processing，
			# 现在立刻报错收尾。
			push_warning("聊天接口没有返回内容就断开了（status=%d）" % http_status)
			on_api_error.emit("错误：接口没有返回内容就断开了")
			_on_process_response_finished()
			return
		_last_http_status = http_status
		if _now() - _last_data_time >= _read_timeout:
			push_warning("聊天接口超过 %.0f 秒没有返回任何数据，已断开" % _read_timeout)
			on_api_error.emit("错误：接口好久没理我了，等太久先断开了")
			_on_process_response_finished()

func _on_process_response_finished():
	_processing = false
	_last_http_status = -1
	_body_bytes = PackedByteArray()
	# 非流式响应：整段 body 收齐了才解析。
	if not _non_stream_body.is_empty():
		var body := _non_stream_body
		_non_stream_body = ""
		_response_parser.process(body)
	_response_parser.clear_cache()
	_disconnect()
	on_finish.emit()

## 从 _body_bytes 里取出所有完整 UTF-8 字符并解码，末尾不完整的 1~3 个字节留在缓冲里。
func _drain_complete_utf8() -> String:
	var cut := utf8_complete_length(_body_bytes)
	if cut <= 0:
		return ""
	var text := _body_bytes.slice(0, cut).get_string_from_utf8()
	_body_bytes = _body_bytes.slice(cut)
	return text

## 返回 bytes 里最长完整 UTF-8 前缀的字节长度（只找最后一个完整字符的边界）。
## 末尾不足一个完整字符的 1~3 个字节不计入，留给下一个 chunk 拼。
static func utf8_complete_length(bytes: PackedByteArray) -> int:
	var n := bytes.size()
	if n == 0:
		return 0
	var i := n - 1
	while i >= 0 and (bytes[i] & 0xC0) == 0x80:
		i -= 1
	if i < 0:
		return n
	var lead := bytes[i]
	var expected := 1
	if (lead & 0x80) == 0:
		expected = 1
	elif (lead & 0xE0) == 0xC0:
		expected = 2
	elif (lead & 0xF0) == 0xE0:
		expected = 3
	elif (lead & 0xF8) == 0xF0:
		expected = 4
	else:
		return n
	if n - i >= expected:
		return n
	return i

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _emit_on_response(content: String):
	on_response.emit(content)
	
func _emit_on_thinking(content: String):
	on_thinking.emit(content)

func set_temperature_enable(enable: bool):
	_temperature_enable = enable
	
func get_temperature_enable():
	return _temperature_enable
	
func set_max_token_enable(enable: bool):
	_max_token_enable = enable
	
func get_max_token_enable(enable: bool):
	return _max_token_enable


## 接口报错的分流。
##
## 「上下文超长」要和别的错误区别对待：它不是配置错了，而是聊得太久了，
## 丢掉一部分旧历史重试一次就能继续，用户根本不需要看到任何报错。
## 其余错误（key 无效、模型名写错等）照旧显示出来，那些是真需要用户处理的。
func _on_parser_error(message: String) -> void:
	if _is_context_overflow(message):
		on_context_overflow.emit(message)
		return
	on_api_error.emit(message)

## 各家服务商对这个错误的措辞不统一，只能按关键词认。认漏了的后果仅仅是
## 退化成显示原始报错，不会更糟。
const CONTEXT_OVERFLOW_HINTS := [
	"context length",
	"context_length_exceeded",
	"maximum context",
	"context window",
	"reduce the length",
	"too many tokens",
	"上下文",
	"长度超",
]

static func _is_context_overflow(message: String) -> bool:
	var lower := message.to_lower()
	for hint in CONTEXT_OVERFLOW_HINTS:
		if lower.contains(hint):
			return true
	return false
