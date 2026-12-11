class_name TransactionSettlement
extends RefCounted
## 联网事务（市场／邮箱／未知岛宝箱）回执结算的类型化结果。
## SETTLED：回执已确认，`progress` 是待持久化的新存档；`http_status`／`result`／`gain_effects` 随之给出。
## REJECTED：正常业务拒绝（金币不足、包满等），存档与待确认事务均不变，`rejection` 可呈现给玩家。
## TECHNICAL_ERROR：协议、回执或存档数据错误，已在 `technical_error()` 原生报错；宿主必须停止调用链，
## 不呈现画面、不重试、不改存档。

enum Status { SETTLED, REJECTED, TECHNICAL_ERROR }

var status: Status = Status.TECHNICAL_ERROR
var progress: Dictionary = {}
var result: Dictionary = {}
var http_status: int = 0
var gain_effects: Array[Dictionary] = []
var rejection: String = ""


static func settled(next: Dictionary, receipt_result: Dictionary, receipt_status: int,
		effects: Array[Dictionary]) -> TransactionSettlement:
	var settlement: TransactionSettlement = TransactionSettlement.new()
	settlement.status = Status.SETTLED
	settlement.progress = next
	settlement.result = receipt_result
	settlement.http_status = receipt_status
	settlement.gain_effects = effects
	return settlement


static func rejected(message: String) -> TransactionSettlement:
	var settlement: TransactionSettlement = TransactionSettlement.new()
	settlement.status = Status.REJECTED
	settlement.rejection = message
	return settlement


## 技术错误在构造处原生报告一次；调用方只按 `status` 终止，不再改写或吞掉。
static func technical_error(message: String) -> TransactionSettlement:
	push_error(message)
	var settlement: TransactionSettlement = TransactionSettlement.new()
	settlement.status = Status.TECHNICAL_ERROR
	return settlement


## 下层（入包检查、库存写入）已在出错处原生报告过的技术错误：只传播终止状态，不重复报告。
static func already_reported() -> TransactionSettlement:
	var settlement: TransactionSettlement = TransactionSettlement.new()
	settlement.status = Status.TECHNICAL_ERROR
	return settlement
