extends Node2D
## 精灵市场 - 属性选择（原生 `Online_Auction_Buy_Attr`）：整页复用初始精灵选择页的
## `game/field/monsters/mastery_view`——原生两条路径本来就是同一个 `Menu_CharacterSelect_Draw`。
##
## 市场模式只作为参数交给组件（`mastery_view.apply_mode`）：标题 287「属性选择」、
## 头部不拼 160「主角的 」、页脚不接 163「正确使用」、OK 不弹「决定吗?」（原生 `n5 = -1`）。
## 本页不写格子、立绘、属性图标与确认框，只转发 Prime 的窗相位与选中属性，并给出命中区。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const MasteryView = preload("res://game/field/monsters/mastery_view/mastery_view.gd")
const PAGE := 2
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


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_names.clear()
	for id: int in ATTR_NAME_IDS:
		_names.append(catalog.text_message(Msg.SOURCE, id))
	$Mastery.call("apply_mode", Msg.Id.MARKET_ATTR_TITLE, false, false, false)
	# 组件原本是给野外用的整页（根 Control 会 STOP 吃点击）：市场页的命中区由 Prime 的
	# RegionButtons 统一给，这里把整棵子树切成只画不接输入。
	$Mastery.call("ignore_input")
	var frame: Control = $Mastery.presentation_window()
	if not frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Market attribute footer sprites are unavailable."
		push_error(last_error)
		return false
	return true


func layout_geometry() -> Dictionary:
	var mastery: MasteryView = $Mastery
	var frame: Control = mastery.presentation_window()
	var area := WindowGeometry.box4_window_frame(frame.window_size)
	var footers: Array[Rect2i] = [frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		frame.footer_rect(WindowTransition.FooterSlot.RIGHT)]
	return {"panel": area, "cells": mastery.slot_rects(), "footers": footers}


func presentation_window() -> Control:
	return $Mastery.presentation_window()


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		$Mastery.visible = false
		_presented = false
		return
	var mastery: Control = $Mastery
	mastery.visible = true
	var attr := int(paint.get("network_market_attr", 0))
	if not _presented:
		if not bool(mastery.call("set_choices", _names, attr)):
			last_error = str(mastery.get("last_error"))
			push_error(last_error)
			return
		_presented = true
		_shown_attr = attr
	elif attr != _shown_attr:
		_shown_attr = attr
		mastery.call("select", attr)
	mastery.window.present_player_phase(state)
	mastery.window.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	mastery.window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
