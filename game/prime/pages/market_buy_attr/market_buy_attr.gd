extends Node2D
## 精灵市场 - 属性选择（原生 `Online_Auction_Buy_Attr`）：整页复用初始精灵选择页的
## `game/field/monsters/mastery_view`——原生两条路径本来就是同一个 `Menu_CharacterSelect_Draw`。
##
## 市场模式只作为参数交给组件（`mastery_view.apply_mode`）：标题 287「属性选择」、
## 头部不拼 160「主角的 」、页脚不接 163「正确使用」、OK 不弹「决定吗?」（原生 `n5 = -1`）。
## 本页不写格子、立绘、属性图标与确认框，只转发 Prime 的窗相位与选中属性，并给出命中区。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const MasteryView = preload("res://game/field/monsters/mastery_view/mastery_view.gd")
const TEMPLATE := preload("res://game/prime/pages/market_buy_attr/market_buy_attr.tscn")
const PAGE := 2
const ATTR_COUNT := 6
## 属性名 154–159：组件只校验候选数量，名字本身不参与绘制。
const ATTR_NAME_IDS: Array[int] = [Msg.Id.MASTERY_NAME_WATER, Msg.Id.MASTERY_NAME_FIRE,
	Msg.Id.MASTERY_NAME_WOOD, Msg.Id.MASTERY_NAME_WIND, Msg.Id.MASTERY_NAME_LIGHT,
	Msg.Id.MASTERY_NAME_DARK]

var last_error := ""
var _catalog: Object
var _names: Array[String] = []
## 组件只在第一次显示或选中变化时铺内容：每帧重铺会重算 6 个立绘。
var _presented := false
var _shown_attr := -1
static var _scene_geometry: Dictionary = {}


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_names.clear()
	for id: int in ATTR_NAME_IDS:
		_names.append(catalog.text_message(Msg.SOURCE, id))
	$Mastery.call("apply_mode", Msg.Id.MARKET_ATTR_TITLE, false, false, false)
	# 组件原本是给野外用的整页（根 Control 会 STOP 吃点击）：市场页的命中区由 Prime 的
	# RegionButtons 统一给，这里把整棵子树切成只画不接输入。
	$Mastery.call("ignore_input")
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK):
		last_error = "Market attribute footer sprites are unavailable."
		push_error(last_error)
		return false
	return true


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Node = TEMPLATE.instantiate()
		var bounds: Control = page.get_node("Bounds")
		var area := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
		var footers: Array[Rect2i] = []
		for footer: Control in [page.get_node("Bounds/Accept"), page.get_node("Bounds/Back")]:
			footers.append(UI.control_rect(footer, area))
		_scene_geometry = {"panel": area, "cells": MasteryView.slot_rects(), "footers": footers}
		page.free()
	return _scene_geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", 0))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state not in UI.BODY_PHASES:
		return result
	result.append_array(Common.grid_regions(data.cells,
		int(paint.get("network_market_attr", 0)), ATTR_COUNT))
	if state == 4:
		result.append(UI._region(TouchCode.Key.OK, data.footers[0]))
		result.append(UI._region(TouchCode.Key.BACK, data.footers[1]))
	return result


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state != -4
	if not visible:
		$Mastery.visible = false
		_presented = false
		return
	var mastery: Control = $Mastery
	mastery.visible = true
	var attr := int(paint.get("network_market_attr", 0))
	if not _presented:
		if not bool(mastery.call("present_passive", _names, attr)):
			last_error = str(mastery.get("last_error"))
			push_error(last_error)
			return
		_presented = true
		_shown_attr = attr
	elif attr != _shown_attr:
		_shown_attr = attr
		mastery.call("select", attr)
	mastery.call("set_phase", state)
	$Bounds/Accept.visible = state == 4
	$Bounds/Back.visible = state == 4
