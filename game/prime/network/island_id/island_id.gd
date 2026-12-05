extends RefCounted
## 未知岛编号的格式与校验：全工程唯一一处（原生 `Online_phnCONVERT2@0x5A614`／
## `Online_phnIsERROR@0x6288C`）。
##
## 编号由存档生成并持有：11 位数字，`01` 开头，后面两组四位数字都不是 0——
## 与原生电话号码的形态一致，所以分组、掩码与「号码错误」判定都能照原生做。
## 页面只管调这里，不自己写分组或掩码。

const LENGTH := 11
## 原生 `Online_phnCONVERT2` 的分组宽度：首组 3、之后每 4 位一组。
const _FIRST_GROUP := 3
const _GROUP := 4


static func generate() -> String:
	var bytes := Crypto.new().generate_random_bytes(12)
	return "01%d%04d%04d" % [bytes.decode_u32(0) % 10,
		bytes.decode_u32(4) % 9000 + 1000, bytes.decode_u32(8) % 9000 + 1000]


## 原生 `Online_phnCONVERT2`：按 3-4-4 插 `-`，再把中间那组四位掩码成 `X`。
## 掩码规则：分组后长度超过 10 时，从 `长度 − 6` 开始向**回**逐字符改成 `X`，碰到 `-` 就停，
## 所以 `01123456789` 显示成 `011-XXXX-6789`（与原生截图里 `090-XXXX-5678` 同形）。
static func masked(value: String) -> String:
	var grouped := grouped_text(value)
	if grouped.length() <= 10:
		return grouped
	var result := grouped
	var index := grouped.length() - 6
	while index >= 0 and grouped[index] != "-":
		result = result.substr(0, index) + "X" + result.substr(index + 1)
		index -= 1
	return result


## 只分组不掩码：本人的编号要能完整读出来告诉别人。
static func grouped_text(value: String) -> String:
	if value.length() <= _FIRST_GROUP:
		return value
	var parts: Array[String] = [value.substr(0, _FIRST_GROUP)]
	var index := _FIRST_GROUP
	while index < value.length():
		parts.append(value.substr(index, _GROUP))
		index += _GROUP
	return "-".join(parts)


## 原生 Online_phnCONVERT：前三位固定，余下从右向左按四位分组；输入十位时为 3-3-4。
static func input_text(value: String) -> String:
	if value.length() <= _FIRST_GROUP:
		return value
	var parts: Array[String] = [value.left(_FIRST_GROUP)]
	var index := _FIRST_GROUP
	var width := (value.length() - index) % _GROUP
	if width == 0:
		width = _GROUP
	while index < value.length():
		parts.append(value.substr(index, width))
		index += width
		width = _GROUP
	return "-".join(parts)


## 原生 `Online_phnIsERROR`：长度不对、不是 `01` 开头、或任一组四位为 0 都算错。
static func is_valid(value: String) -> bool:
	if value.length() != LENGTH or not value.is_valid_int():
		return false
	return value.begins_with("01") and int(value.substr(3, 4)) > 0 and \
		int(value.substr(7, 4)) > 0
