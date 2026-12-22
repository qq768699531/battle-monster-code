extends RefCounted

## 每笔联网交易固定一个存档槽。先写盘，再更新入口共用的槽位缓存；
## 回执被拒绝或保存失败时，不发布候选进度，也不触发获得提示。
var index: int
var _store: RefCounted
var _cache: Array[Dictionary]


func _init(store: RefCounted, cache: Array[Dictionary], slot: int) -> void:
	_store = store
	_cache = cache
	index = slot


func read() -> Dictionary:
	return _store.load_slot(index)


func publish(progress: Dictionary) -> void:
	if index >= 0 and index < _cache.size():
		_cache[index] = progress


func commit(progress: Dictionary) -> int:
	var error: int = _store.save(index, progress)
	if error == OK:
		publish(progress)
	return error


## 邮箱和市场需要回读日志并校验身份，校验通过后才由会话发布原始进度。
func write_journal(progress: Dictionary, label: String) -> Dictionary:
	var error: int = _store.save(index, progress)
	if error != OK:
		push_error("无法保存%s事务：%s；未发送请求。" % [label, error_string(error)])
		return {}
	var saved := read()
	if saved.get("status") != "ready":
		push_error("%s事务已写入，但无法重新读取。" % label)
		return {}
	return saved.progress


func commit_receipt(settled: TransactionSettlement, confirmed: Callable, label: String) -> bool:
	if not confirmed.call(settled):
		return false
	var error := commit(settled.progress)
	if error != OK:
		push_error("%s回执已确认，但存档写入失败：%s。" % [label, error_string(error)])
		return false
	return true
