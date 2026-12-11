class_name TransactionPreparation
extends RefCounted
## 联网事务（市场／邮箱／未知岛宝箱）发送前本地准备的类型化结果。
## PREPARED：`progress` 是已写入待确认事务、待宿主持久化的存档副本。
## REJECTED：正常业务拒绝（金币不足、出战精灵不能交易等），存档不变，`rejection` 可呈现给玩家。
## TECHNICAL_ERROR：参数、存档或资源错误，已在 `technical_error()` 原生报错；宿主停止调用链，
## 不呈现画面、不重试、不发请求。

enum Status { PREPARED, REJECTED, TECHNICAL_ERROR }

var status: Status = Status.TECHNICAL_ERROR
var progress: Dictionary = {}
var rejection: String = ""


static func prepared(next: Dictionary) -> TransactionPreparation:
	var preparation: TransactionPreparation = TransactionPreparation.new()
	preparation.status = Status.PREPARED
	preparation.progress = next
	return preparation


static func rejected(message: String) -> TransactionPreparation:
	var preparation: TransactionPreparation = TransactionPreparation.new()
	preparation.status = Status.REJECTED
	preparation.rejection = message
	return preparation


## 技术错误在构造处原生报告一次；调用方只按 `status` 终止。
static func technical_error(message: String) -> TransactionPreparation:
	push_error(message)
	return TransactionPreparation.new()


## 下层已在出错处原生报告过的技术错误：只传播终止状态，不重复报告。
static func already_reported() -> TransactionPreparation:
	return TransactionPreparation.new()