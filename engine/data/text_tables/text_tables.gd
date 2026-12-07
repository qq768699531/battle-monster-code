extends Resource
class_name TextTables

## 文本结构总表：源标识 → payload（与原生一致的结构字典）。
##
## 只存结构（记录号、分组、flags、opcode 序列），正文由组装层提供的翻译资源保存。

@export var payloads: Dictionary = {}
@export var translations: Array[Translation] = []
