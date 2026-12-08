extends "res://tests/unit/gut_case.gd"
## 混合实现的不变式（原 `test_ani_blend_copies`）：**没有任何材质读目标缓冲区**。
##
## 原生 `JC_grpSetMODE` 改的是 GL 混合状态，`EFC_pixel_*` 只是少数模式的软件分支；重制版一度把
## 所有模式都改成读屏幕纹理模拟，于是每个读屏图层前面都得有一个 `BackBufferCopy`
## 拷贝点——野外一屏几十个物件、每个 ANI 十几层，整屏 blit 叠到 798 次/帧，Web/手机上直接卡到
## 不能玩。现在模式落到三个固定功能混合状态上（`native_blend_mix/mul/add`），一条规则取代了原来
## 的「每人一个拷贝点」：
##   1. 场景里不许有 `BackBufferCopy`，也不许再引用旧的读屏 shader；
##   2. 三个混合 shader 与共享 include 里不许出现屏幕纹理采样；
##   3. 场景材质的模式必须落在对应族的 shader 上（mix 0/8/14/18，mul 20，add 22/21/23）。
##
## 21（滤色）与 23（取大变亮）没有固定功能等价物，按加算近似——这是唯一允许的观感差。
## 验收（2026-12-01，13 个混合场景 / 616 帧，对旧读屏实现逐像素比对）：差异像素 ≤1.88%、
## 最大通道差 ≤97/255；`elogo`／`map11/12/13` 为 0 差异。光晕类最明显（加算更亮更大），
## 试过改用标准 alpha 混合更差（2.01%／194），故保留加算；还原光晕需要恢复单次读屏，
## 与「全仓库不采样屏幕纹理」互斥，见 `native_blend_add.gdshader` 文件头。

const SCENE_ROOTS := ["res://content", "res://game", "res://engine"]
const BLEND_DIR := "res://engine/anim/native_blend/"
## 拆开写，免得这条判据自己的源码命中「全仓库 0 处采样」的 grep。
const SCREEN_TEXTURE_HINT := "hint_" + "screen_texture"
const LEGACY_SHADER := "native_touch_blend"
const FAMILY_BY_MODE := {0: "mix", 8: "mix", 14: "mix", 18: "mix", 20: "mul", 22: "add", 21: "add",
	23: "add"}
const MATERIAL_HEADER := "[sub_resource type=\"ShaderMaterial\""


func test_no_scene_keeps_a_back_buffer_copy() -> void:
	var offenders: Array[String] = []
	for path in _paths(SCENE_ROOTS, ".tscn"):
		var text := FileAccess.get_file_as_string(path)
		if text.contains("BackBufferCopy") or text.contains(LEGACY_SHADER):
			offenders.append(path)
	assert_eq(offenders, [] as Array[String], "场景里不应再有 BackBufferCopy／读屏 shader")


func test_blend_shaders_never_sample_the_screen() -> void:
	var offenders: Array[String] = []
	for path in _paths([BLEND_DIR], ".gdshader") + _paths([BLEND_DIR], ".gdshaderinc"):
		if FileAccess.get_file_as_string(path).contains(SCREEN_TEXTURE_HINT):
			offenders.append(path)
	assert_eq(offenders, [] as Array[String], "混合 shader 不许采样屏幕纹理")


func test_materials_use_the_family_for_their_mode() -> void:
	var offenders: Array[String] = []
	for path in _paths(SCENE_ROOTS, ".tscn"):
		var text := FileAccess.get_file_as_string(path)
		var resources := _ext_resources(text)
		for block in _material_blocks(text):
			var mode := 23
			if block.contains("native_mode = "):
				mode = int(block.split("native_mode = ")[1].split("\n")[0].strip_edges())
			var expected: String = FAMILY_BY_MODE.get(mode, "add")
			var shader_path := ""
			if block.contains("shader = ExtResource(\""):
				var shader_id := block.split("shader = ExtResource(\"")[1].split("\"")[0]
				shader_path = resources.get(shader_id, "")
			if not shader_path.ends_with("native_blend_%s.gdshader" % expected) and \
					shader_path.contains("native_blend_"):
				offenders.append("%s: 模式 %d 应走 %s，实为 %s" % [path.get_file(), mode,
					expected, shader_path.get_file()])
	assert_eq(offenders, [] as Array[String], "每个材质的模式要落在对应族的 shader 上")


## `ext_resource` id → 路径，用于把材质里的 `shader = ExtResource("id")` 解析回文件。
func _ext_resources(text: String) -> Dictionary:
	var resources := {}
	for line in text.split("\n"):
		if not line.begins_with("[ext_resource"):
			continue
		var path := _attribute(line, "path=")
		var id := _attribute(line, "id=")
		if path != "" and id != "":
			resources[id] = path
	return resources


func _attribute(line: String, prefix: String) -> String:
	var marker := " %s\"" % prefix
	if not line.contains(marker):
		return ""
	return line.split(marker)[1].split("\"")[0]


## 场景文本里的 ShaderMaterial 段：从段头到下一个 `[` 之前。
func _material_blocks(text: String) -> Array[String]:
	var blocks: Array[String] = []
	var cursor := 0
	while true:
		var start := text.find(MATERIAL_HEADER, cursor)
		if start < 0:
			break
		var body_start := text.find("\n", start) + 1
		var body_end := text.find("\n[", body_start)
		if body_end < 0:
			body_end = text.length()
		blocks.append(text.substr(body_start, body_end - body_start))
		cursor = body_end
	return blocks


func _paths(roots: Array, extension: String) -> Array[String]:
	var out: Array[String] = []
	for root: String in roots:
		_collect(root, extension, out)
	return out


func _collect(directory: String, extension: String, out: Array[String]) -> void:
	var dir := DirAccess.open(directory)
	if dir == null:
		return
	for name in dir.get_files():
		if name.ends_with(extension):
			out.append(directory.path_join(name))
	for child in dir.get_directories():
		_collect(directory.path_join(child), extension, out)
