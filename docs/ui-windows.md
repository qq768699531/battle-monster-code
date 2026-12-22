# 窗口与确认框管理

同一帧里只允许一扇窗口和一个确认框，并且只要还有窗层显示，窗层下面的场景就要压成
「黑色半透明 + 模糊」。这两件事都由 autoload `UiWindows`
（[`engine/ui/window_manager/ui_window_manager.gd`](../engine/ui/window_manager/ui_window_manager.gd)）统一管，
各页的 `WindowTransition` 只负责自己的开合动画与正文。

## 1. 两套窗层，两个槽

| 槽（`Kind`） | 原生绘制入口 | 本工程的实现 |
| --- | --- | --- |
| `WINDOW` | `Menu_win_Box4_DrawWindow` | `WindowTransition.kind = BOX4`（页窗口，带标题条／页脚） |
| `DIALOG` | `Menu_win_Box2_DrawWindow` | `WindowTransition.kind = BOX2`（`confirm_box` 一类确认框） |

两个槽互不顶替：确认框可以叠在窗口上（公会挑战、任务详情的「是／否」），窗口不会因此收起。
同一槽同一个宿主里只能留一扇。

## 2. 宿主与栈

- **宿主**＝窗层入栈时的父节点（`get_parent()`）。同一个宿主里同类的窗层才互相顶替；
  图鉴、菜单里的二级窗虽然都叫「窗口」，但分属不同宿主，各自只占自己那一层。
- 入栈顺序就是栈序（栈底在前），`entries()` 可以取快照做诊断。
- 关窗不等同于 `hide()`：管理器监听窗层的 `visibility_changed` 与 `tree_exited`，
  窗层真正不可见（关窗动画播完、整页被宿主收起、被释放）时才出栈。

旧窗层的去向由**开窗方**决定。动画窗和自绘页通过 `engine/ui/window_manager/window_layer.gd`
共享 `keep_previous` 和窗口登记逻辑，各自判断开窗状态和槽位；仅复用脚本，不继承场景。

| 取值 | 行为 |
| --- | --- |
| `false`（默认） | `Previous.DISMISS`：旧窗层出栈并由管理器收起，调用方自己关窗／释放。对应原生「一页换一页」。 |
| `true` | `Previous.KEEP_HIDDEN`：旧窗层留在栈里先收起，本窗层出栈时自动恢复显示。对应菜单收起 `Frame` 后开二级选择窗、野外商店列表开食物制作（`food_shop.tscn` 的 `keep_previous`）那一类。 |

## 3. 背景层

整个场景只建一个 `ScreenShade`（`engine/ui/screen_shade`），挂在**最底层可见窗层的紧前面**：

- 同一个父节点、同一个 `z_index`、树序排在窗层前面 ⇒ 压住窗层下面的场景，不盖窗层本身；
- 最底层按有效 `z_index`（`z_as_relative` 会把祖先的 `z_index` 累加）取最小，所以确认框
  叠在窗口上时背景仍然只在窗口下面，不会把窗口也糊掉；
- 固定铺 `400×240` 逻辑屏幕，不跟父矩形走——图鉴的 `Book` 根节点没有尺寸；
- 最后一扇窗层收起时隐藏（实例保留，下次开窗继续用）。栈空了先等 `SESSION_GRACE_FRAMES`
  帧再收：换页时栈会瞬间变空（前一页收起、后一页入栈），宽限期内有新窗入栈就沿用
  同一张定格帧、不重新抓帧（否则切窗时会闪一帧「没有半透明模糊」）。

模糊与压暗在 `menu_map_blur.gdshader` 里做：3×3 盒式模糊（步长固定 1 个逻辑像素）叠加
`COLOR.a = 0.5` 的压暗，对应原生 `Field_Basic_Capture`／`Battle_info_Capture` 的
`JC_grpFillBLUR`。这张图按原生一样**只抓一次**：会话的第一扇窗层入栈时，独立视口只读取
场景画布位，等宿主把 HUD 收起后的那一帧画完再读回（`UiWindows.background()`）；窗口、遮罩、
触控使用另一画布位，消息与点击反馈使用独立画布，均不进入快照。抓帧不改变这些节点的可见性、
透明度或父节点。同一会话里的子窗（确认框、二级页）共用
这一张，栈空了才换掉。所以背景是**定格帧**、不是实时屏幕——直接采样屏幕纹理
要渲染器自己拷 back buffer，拷到的帧可能与窗层下面的实际画面不一致（2026-11-29 实测：飞艇
地图的下半截图块在背景层里整块消失，`CanvasLayer` 的背景还在）。需要换一张时调
`UiWindows.set_background()`／`ScreenShade.set_snapshot()`。

场景画布位同时包含野外和战斗中的视觉特效。全黑画面也可能是有效的场景特效，因此保留；
空图像会显式报错，不用颜色推测抓帧是否成功。

## 4. 接入方式

窗口自己声明契约，**宿主页与调用方不调任何登记接口**（没有 `register_window` 这类外部调用）：

| 窗类 | 接入方式 |
| --- | --- |
| `WindowTransition` 及其子类 | 可见且相位不是 0／-4 就算开窗：`_ready`、可见性变化与 `phase` 赋值都会自己同步，开着的入栈、关掉的出栈；占哪个槽看 `kind`，旧窗去向看 `keep_previous`。 |
| 六列物品列表 | 获得物品、商店买卖、料理、队伍装备和战斗物品继承 `game/field/runtime/item_grid_window/item_grid_page.tscn`。窗口和正文只在这里装配一次。 |
| `confirm_box`（Box2 确认框族） | 逃跑、战败、旅店、传送和属性分配继承 `engine/ui/confirm_box/confirm_box.tscn`，只在根节点设置脚本和初始显隐。存档和捕获提示由 `box2_prompt` 调用同一组件。 |
| 自绘全屏页（如菜单 `menu_view`）| 继承 `engine/ui/self_drawn_window/self_drawn_window.gd`：可见即开窗、隐藏即关窗，`window_kind_slot`／`keep_previous` 在场景里声明。 |
| 主菜单子页（环境设定／帮助／支持／网络连接…）| 由页里的窗框（`settings_view` 本身、各页的 `Frame`）自己入栈，宿主 `PrimeView` 只管分发 `paint`；存档槽页的窗框（`background.tscn` 的 `Box`）同理。 |

### 选择布局

- 六列物品列表用 `item_grid_body.tscn`。普通物品三行，技能书和料理两行。页面选择行数、分类和余额显隐，传入计数、价格与详情，不设置节点坐标。料理材料通过 `set_custom_detail()` 放入同一详情区域。
- 纯提示用 `present_status()`，单键提示用 `present_message()`，双选用 `present_select()`。通用确认框负责折行、尺寸、选项和按键，业务脚本负责默认选择与完成回调。数量与单价联动由已有的 `quantity_dialog` 管理。
- 导出时避免修改继承场景的内部节点属性。新增状态通过组件接口传入，在源码和导出包中分别检查点击、开关和复用。

窗口只实现三个契约方法：`window_open()`（现在算不算开着）、`window_kind()`（窗口还是确认框）、
`window_previous()`（旧窗出栈还是收起）。管理器 `sync()` 只调这三个方法，不认具体窗类。

- 启动场景静态持有等待提示，动态野外、战斗和演出置于其前面的内容宿主。等待提示的模态命中区
  遮挡下层输入，视觉遮罩在操作按钮之下；提示关闭后随启动场景一起释放。

- 标题由 `WindowTransition.set_title()` 设置。正文通过 `set_content()` 或 `set_body_content()` 交给窗口。
- Box4 用 `window.configure_footer_options(assets, [Footer.Glyph.OK, Footer.Glyph.BACK], handle_key)`
  声明图标和按键回调。用 `set_footer_options([...])` 替换整组，空数组清空。OK 和发送占左侧，
  BACK 在右侧，其余图标居中。相同位置只能选一项。仅稳态显示，点击分别走 Enter、Escape、0。
  已有统一触控路由的页面省略回调。测试用 `footer_rect()` 点击实际位置，不在正文另放透明按钮。
- Box2 用 `present_dialog(text, ConfirmBox.Footer.YES_NO, selected)` 配置自身底部一排。
  `NONE` 无按钮，`OK` 单键，`YES_NO` 双选。双选默认选“否”，数量调整时传 -1 暂不选中。
  每次切换时正文和按钮一起入队。确认框不另绘 Box4 图标。露出的外层图标按当前页面状态处理，
  被遮挡处由最上层控件接收输入。
  仅 BOX4 完全展开（相位 4）且未等待时显示页面请求的按键。打开和关闭期间，按键和
  `set_footer_content()` 注册的自定义热区一起隐藏。复用窗口时应按当前入口重新设置各键。

- 窗口开合始终由自身的 `AnimationPlayer` 播放。宿主只请求开关并读取相位和结束事件，
  不自行计时、插值或采样动画轨道。

- **冻结判据**：`WindowTransition.any_open()` 转发到 `UiWindows.any_open()`，野外据此停住推进
  （`field_runtime` 的 `_field_paused()`）。

管理器只抓这一张定格帧（`_begin_window_session()`），不销毁页面、不替页面决定生命周期；
它维护栈、可见性、定格帧与背景层的挂载位置。挂载会改树，所以统一推迟到空闲帧
（`_apply_shade.call_deferred()`）执行。

## 5. 验证

`tests/unit/test_window_manager.gd` 覆盖：背景层紧贴窗层前面、第二个窗口顶掉第一个、
确认框与窗口共存、会话首窗定格一帧且子窗复用同一张、`keep_previous` 的恢复、最后一扇收起后背景层与冻结判据一起复位，
以及主菜单子页里的窗框（`settings_view`）自己入栈／回标题页出栈。
