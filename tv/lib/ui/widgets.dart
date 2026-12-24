// Colors, text and the focusable controls a TV remote drives: buttons,
// and "spinners" whose value changes with left and right.

import 'dart:math' as math;
import 'dart:ui' as ui show KeyEventDeviceType;

import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../engine/types.dart';
import 'icons.dart';
import 'play.dart';
import 'privacy.dart';
import 'sound.dart';
import 'store.dart';

const white = Color(0xffffffff);
const black = Color(0xff000000);
const bg = Color(0xff091d27);
const textColor = Color(0xffeff8f6);
const muted = Color(0xff94b5bb);
const accent = Color(0xfff5bd69);
const accentHi = Color(0xfffbd79c);
const panel = Color(0xf00e2833);
const chip = Color(0xff1b4150);
const chipHi = Color(0xff255565);
const line = Color(0x17ffffff);
const danger = Color(0xffff7b7b);
const ok = Color(0xff73d677);

Color lordFill(int color) => Color(colors[color % colors.length].fill);
Color lordDark(int color) => Color(colors[color % colors.length].dark);

const tTitle = TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: textColor, height: 1.2);
const tBody = TextStyle(fontSize: 15, color: textColor, height: 1.3);
const tMuted = TextStyle(fontSize: 14, color: muted, height: 1.3);
const tSmall = TextStyle(fontSize: 12.5, color: muted, height: 1.25);

bool isActivate(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.select ||
    k == LogicalKeyboardKey.enter ||
    k == LogicalKeyboardKey.numpadEnter ||
    k == LogicalKeyboardKey.gameButtonA ||
    k == LogicalKeyboardKey.space;

/// The direction a key steers: the arrows, or W, A, S and D.
LogicalKeyboardKey arrowOf(LogicalKeyboardKey k) => _wasd[k] ?? k;

final _wasd = {
  LogicalKeyboardKey.keyW: LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.keyA: LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.keyS: LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.keyD: LogicalKeyboardKey.arrowRight,
};

/// W, A, S and D move focus as the arrows do.
final wasdShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.keyW): DirectionalFocusIntent(TraversalDirection.up),
  SingleActivator(LogicalKeyboardKey.keyA): DirectionalFocusIntent(TraversalDirection.left),
  SingleActivator(LogicalKeyboardKey.keyS): DirectionalFocusIntent(TraversalDirection.down),
  SingleActivator(LogicalKeyboardKey.keyD): DirectionalFocusIntent(TraversalDirection.right),
};

/// Whether people are steering with keys (the remote, a keyboard) or a mouse.
/// Moving or clicking a mouse hides the bold focus ring; an arrow key or Tab brings it back.
class InputMode {
  static final keyboard = ValueNotifier<bool>(true);

  /// The last pointer was a finger (or a mouse with hover turned off): there
  /// is no hover, so a choice that can be previewed takes two taps (the first
  /// shows it, the second does it).
  static final touch = ValueNotifier<bool>(false);

  /// Whether a mouse's hover counts. Off, a mouse acts like a finger, to try
  /// out a touch screen on a desktop.
  static final hover = ValueNotifier<bool>(true);

  /// The keys that bring back the remote's way of steering: arrows, Tab,
  /// select (Enter, Space) and back (Esc, Backspace).
  static final _keys = {
    ..._navKeys,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.goBack,
  };
  static final _navKeys = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.tab,
  };

  static void init() {
    hover.value = Store.hover;
    HardwareKeyboard.instance.addHandler((e) {
      if (e is KeyDownEvent) Play.how = _keyKind(e);
      if (e is KeyDownEvent && _keys.contains(arrowOf(e.logicalKey))) {
        keyboard.value = true;
        touch.value = false;
      }
      return false;
    });
    // Only a press switches to pointer mode; a mouse merely moving does not.
    GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
      if (e is! PointerDownEvent) return;
      final finger = e.kind == PointerDeviceKind.touch || e.kind == PointerDeviceKind.stylus;
      Play.how = finger ? 'touch' : 'mouse';
      touch.value = finger || !hover.value;
      keyboard.value = false;
    });
  }

  /// What a key was pressed on, for the record of a game (play.dart): a
  /// gamepad, a TV's remote or a keyboard, as far as the device says.
  static String _keyKind(KeyEvent e) {
    final k = e.logicalKey;
    final gamepad = e.deviceType == ui.KeyEventDeviceType.gamepad || e.deviceType == ui.KeyEventDeviceType.joystick;
    if (gamepad || k == LogicalKeyboardKey.gameButtonA || k == LogicalKeyboardKey.gameButtonB) return 'gamepad';
    final remote = e.deviceType == ui.KeyEventDeviceType.directionalPad || e.deviceType == ui.KeyEventDeviceType.hdmi;
    return remote || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.goBack ? 'remote' : 'keyboard';
  }
}

/// The focus ring every control shares: a bright outline, slightly larger.
/// With a mouse the ring hides, and the control under the pointer lights up gently instead.
/// Whether the screen is taller than it is wide (a phone held upright).
bool isPortrait(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.height > s.width;
}

/// [width], or less on a narrow screen, keeping [margin] on each side.
double fitWidth(BuildContext context, double width, {double margin = 16}) => math.min(width, MediaQuery.sizeOf(context).width - 2 * margin);

class FocusFrame extends StatefulWidget {
  final bool focused;
  final bool primary;
  final bool selected;
  final bool enabled;
  final Widget child;
  final EdgeInsets padding;
  final Color? tint;
  const FocusFrame({
    super.key,
    required this.focused,
    required this.child,
    this.primary = false,
    this.selected = false,
    this.enabled = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.tint,
  });

  @override
  State<FocusFrame> createState() => _FocusFrameState();
}

class _FocusFrameState extends State<FocusFrame> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: InputMode.keyboard,
    builder: (context, keys, _) => MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        if (InputMode.hover.value) setState(() => _hover = true);
      },
      onExit: (_) => setState(() => _hover = false),
      child: _frame(keys && widget.focused, !keys && _hover && widget.enabled),
    ),
  );

  Widget _frame(bool focused, bool hover) {
    final FocusFrame(:selected, :enabled, :padding, :tint, :child) = widget;
    // Steering with keys, only the focused button is lit: the primary one is
    // filled only while it has focus, so two buttons never both look chosen.
    final keys = InputMode.keyboard.value;
    final primary = widget.primary && (focused || !keys);
    final base = primary ? accent : (selected ? chipHi : chip);
    final lit = focused ? (primary ? accentHi : const Color(0xff2f6d80)) : base;
    // Hover only lifts the color a little and draws a faint edge.
    final fill = !enabled ? chip.withValues(alpha: 0.45) : (hover ? Color.lerp(base, white, primary ? 0.12 : 0.07)! : lit);
    return AnimatedScale(
      scale: focused ? 1.04 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        constraints: BoxConstraints(minHeight: keys ? 0 : 48),
        padding: padding,
        decoration: BoxDecoration(
          gradient: primary && enabled
              ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(fill, white, .15)!, fill])
              : null,
          color: fill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? white : (selected ? (tint ?? accent) : (hover ? const Color(0x33ffffff) : const Color(0x00000000))),
            width: focused ? 3 : (hover ? 1.5 : 2),
          ),
          boxShadow: focused ? [BoxShadow(color: (tint ?? accent).withValues(alpha: 0.55), blurRadius: 16)] : null,
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: primary && enabled ? const Color(0xff2a1a05) : (enabled ? (widget.primary ? accent : textColor) : muted),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: primary ? const Color(0xff2a1a05) : textColor),
            child: child,
          ),
        ),
      ),
    );
  }
}

class TvButton extends StatefulWidget {
  final String label;
  final String? sub;
  final String? icon;
  final Color? dot;

  /// Small dots after the label (as for the lords in a saved game).
  final List<Color> dots;
  final VoidCallback? onPressed;
  final bool primary;
  final bool selected;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool expand;

  /// Called when the button is pointed at, by focus (the remote) or by a mouse
  /// passing over it: a chance to preview what pressing it would do.
  final VoidCallback? onPreview;

  /// Called when it stops being pointed at (focus moves on, the mouse leaves).
  final VoidCallback? onUnpreview;
  const TvButton(
    this.label, {
    super.key,
    this.sub,
    this.icon,
    this.dot,
    this.dots = const [],
    this.onPressed,
    this.primary = false,
    this.selected = false,
    this.autofocus = false,
    this.focusNode,
    this.expand = true,
    this.onPreview,
    this.onUnpreview,
  });
  @override
  State<TvButton> createState() => _TvButtonState();
}

class _TvButtonState extends State<TvButton> {
  void _press() {
    Sound.play('select', gain: 0.8);
    widget.onPressed!();
  }

  /// A tap. With a finger on a button that can be previewed, the first tap
  /// previews (and selects) it and only a tap on the selected one does it.
  void _tap() {
    if (InputMode.touch.value && widget.onPreview != null && !widget.selected) {
      Sound.focus(force: true);
      widget.onPreview!();
      return;
    }
    _press();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final enabled = w.onPressed != null;
    return Focus(
      focusNode: w.focusNode,
      autofocus: w.autofocus,
      canRequestFocus: enabled,
      skipTraversal: !enabled,
      onFocusChange: (f) {
        if (f) {
          w.onPreview?.call();
          Sound.focus();
          Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 150));
        } else {
          w.onUnpreview?.call();
        }
      },
      onKeyEvent: (node, e) {
        if (e is KeyDownEvent && isActivate(e.logicalKey) && enabled) {
          _press();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: enabled ? _tap : null,
        child: MouseRegion(
          onEnter: w.onPreview == null
              ? null
              : (e) {
                  if (e.kind == PointerDeviceKind.mouse && InputMode.hover.value) w.onPreview!();
                },
          onExit: w.onUnpreview == null
              ? null
              : (e) {
                  if (e.kind == PointerDeviceKind.mouse) w.onUnpreview!();
                },
          // Lit from the focus node itself (Focus.of rebuilds on every change),
          // never from a copy of it that could fall out of step.
          child: Builder(
            builder: (context) => FocusFrame(
              focused: Focus.of(context).hasPrimaryFocus,
              primary: w.primary,
              selected: w.selected,
              enabled: enabled,
              tint: w.dot,
              child: Builder(
                builder: (context) {
                  final dark = DefaultTextStyle.of(context).style.color ?? textColor;
                  return Row(
                    mainAxisSize: w.expand ? MainAxisSize.max : MainAxisSize.min,
                    children: [
                      if (w.dot != null) ...[Dot(w.dot!), const SizedBox(width: 8)],
                      if (w.icon != null) ...[GameIcon(w.icon!, size: 20, color: dark), const SizedBox(width: 8)],
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (w.dots.isEmpty)
                              Text(w.label, overflow: TextOverflow.ellipsis)
                            else
                              Row(
                                children: [
                                  Flexible(child: Text(w.label, overflow: TextOverflow.ellipsis)),
                                  for (final c in w.dots) ...[const SizedBox(width: 6), Dot(c, size: 11)],
                                ],
                              ),
                            if (w.sub != null)
                              Text(
                                w.sub!,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, color: dark.withValues(alpha: 0.8)),
                              ),
                          ],
                        ),
                      ),
                      if (w.selected && !w.primary) ...[const SizedBox(width: 6), GameIcon('check', size: 18, color: accent)],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A setting changed with left and right (OK steps forward too).
class TvSpinner<T> extends StatefulWidget {
  final String label;
  final List<T> values;
  final T value;
  final String Function(T) show;
  final ValueChanged<T> onChanged;
  final String? help;

  final bool wrap;
  final bool autofocus;
  final Color? dot;
  final FocusNode? focusNode;
  const TvSpinner({
    super.key,
    required this.label,
    required this.values,
    required this.value,
    required this.show,
    required this.onChanged,
    this.help,
    this.wrap = true,
    this.autofocus = false,
    this.dot,
    this.focusNode,
  });
  @override
  State<TvSpinner<T>> createState() => _TvSpinnerState<T>();
}

class _TvSpinnerState<T> extends State<TvSpinner<T>> {
  void _step(int d) {
    final w = widget;
    final i = w.values.indexOf(w.value);
    var j = i + d;
    if (w.wrap) {
      j %= w.values.length;
    } else if (j < 0 || j >= w.values.length) {
      return;
    }
    Sound.tick();
    w.onChanged(w.values[j]);
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    onFocusChange: (f) {
      if (f) {
        Sound.focus();
        Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 150));
      }
    },
    onKeyEvent: _onKey,
    // Lit from the focus node itself, as for buttons.
    child: ValueListenableBuilder<bool>(valueListenable: InputMode.keyboard, builder: (context, keys, _) => _body(Focus.of(context).hasPrimaryFocus)),
  );

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = arrowOf(e.logicalKey);
    if (k == LogicalKeyboardKey.arrowLeft) {
      _step(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (isActivate(k) && e is KeyDownEvent) {
      _step(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _body(bool focused) {
    final w = widget;
    final keys = InputMode.keyboard.value;
    final i = w.values.indexOf(w.value);
    Widget arrow(String glyph, int step) {
      final enabled = w.wrap || (i + step >= 0 && i + step < w.values.length);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _step(step),
        child: SizedBox(
          width: keys ? 26 : 40,
          height: keys ? 26 : 44,
          child: Center(
            child: Text(glyph, style: TextStyle(fontSize: 21, height: 1, color: enabled ? accent : muted.withValues(alpha: 0.4))),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () => _step(1),
      child: FocusFrame(
        focused: focused,
        tint: w.dot,
        padding: EdgeInsets.fromLTRB(12, keys ? 6 : 4, 6, keys ? 6 : 4),
        child: LayoutBuilder(
          builder: (context, box) {
            // Reserve the same trailing column for every value. Only the
            // explanation on the left can change the height of the row.
            final width = math.min(keys ? 156.0 : 178.0, box.maxWidth * .58);
            return Row(
              children: [
                if (w.dot != null) ...[Dot(w.dot!), const SizedBox(width: 8)],
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: w.help != null && !keys && box.maxWidth < 400 ? 52 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(w.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                        if (w.help != null) ...[const SizedBox(height: 3), Text(w.help!, style: tSmall.copyWith(fontWeight: FontWeight.w400))],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: width,
                  decoration: const BoxDecoration(color: Color(0x65091d27), borderRadius: BorderRadius.all(Radius.circular(9))),
                  child: Row(
                    children: [
                      arrow('‹', -1),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(w.show(w.value), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      arrow('›', 1),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A card over the screen, dimmed behind it, holding focus while it's up.
Widget overlayCard(List<Widget> children, {double width = 460}) => Container(
  color: const Color(0xb3040e14),
  alignment: Alignment.center,
  padding: const EdgeInsets.symmetric(vertical: 24),
  child: Container(
    width: width,
    decoration: BoxDecoration(
      color: const Color(0xff102c38),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: line),
      boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 40)],
    ),
    child: FocusScope(
      autofocus: true,
      // Scrolls (following focus) if it is ever taller than the screen.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(26),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ),
  ),
);

class Dot extends StatelessWidget {
  final Color color;
  final double size;
  const Dot(this.color, {super.key, this.size = 12});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0x42000000)),
    ),
  );
}

/// Goods as icons with counts, e.g. for a stockpile or a trade.
class StockView extends StatelessWidget {
  final Stock stock;
  final bool compact;
  final double size;
  const StockView(this.stock, {super.key, this.compact = false, this.size = 15});
  @override
  Widget build(BuildContext context) {
    final items = [
      for (final g in goods)
        if (!compact || stock[g] > 0) g,
    ];
    if (items.isEmpty) {
      return Text(
        'nothing',
        style: TextStyle(fontSize: size, color: muted),
      );
    }
    return Wrap(
      spacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final g in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GameIcon(g, size: size + 3, color: goodColors[g]!),
              const SizedBox(width: 3),
              Text(
                '${stock[g]}',
                style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: stock[g] > 0 ? textColor : muted),
              ),
            ],
          ),
      ],
    );
  }
}

String costText(Stock cost) => [
  for (final g in goods)
    if (cost[g] > 0) '${cost[g]} $g',
].join(' + ');
String stockText(Stock s) => s.isEmpty ? 'nothing' : costText(s);

/// Sound and ambience settings, shared by the setup screen and the menu.
class SoundSettings extends StatefulWidget {
  final bool row;
  const SoundSettings({super.key, this.row = false});
  @override
  State<SoundSettings> createState() => _SoundSettingsState();
}

class _SoundSettingsState extends State<SoundSettings> {
  @override
  Widget build(BuildContext context) {
    final level = TvSpinner<SoundLevel>(
      label: 'Sound',
      values: SoundLevel.values,
      value: Sound.level,
      show: (l) => soundLevelNames[l]!,
      help: 'Soft for quiet play, Full for deeper bass.',
      onChanged: (l) => setState(() => Sound.setLevel(l)),
    );
    final ambience = TvSpinner<bool>(
      label: 'Wind and sea',
      values: const [false, true],
      value: Sound.ambience,
      show: (on) => on ? 'On' : 'Off',
      help: 'A quiet background during the game.',
      onChanged: (on) => setState(() => Sound.setAmbience(on)),
    );
    return widget.row && MediaQuery.sizeOf(context).width >= 560
        ? Row(
            children: [
              Expanded(child: level),
              const SizedBox(width: 10),
              Expanded(child: ambience),
            ],
          )
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [level, const SizedBox(height: 6), ambience]);
  }
}

/// How quickly the computer lords move.
class SpeedSettings extends StatefulWidget {
  const SpeedSettings({super.key});
  @override
  State<SpeedSettings> createState() => _SpeedSettingsState();
}

class _SpeedSettingsState extends State<SpeedSettings> {
  @override
  Widget build(BuildContext context) => TvSpinner<String>(
    label: 'Computer speed',
    values: const ['slow', 'normal', 'fast'],
    value: Store.speed,
    show: (v) => const {'slow': 'Slow', 'normal': 'Normal', 'fast': 'Fast'}[v]!,
    help: 'Pause between computer moves.',
    onChanged: (v) => setState(() => Store.speed = v),
  );
}

/// A desktop (macOS, Windows, Linux), where a mouse is likely.
bool get desktop => const {TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux}.contains(defaultTargetPlatform);

/// On a desktop: whether the mouse's hover counts. Off, it acts like a finger
/// (a preview takes a first tap), to try out a touch screen.
class HoverSettings extends StatefulWidget {
  const HoverSettings({super.key});
  @override
  State<HoverSettings> createState() => _HoverSettingsState();
}

class _HoverSettingsState extends State<HoverSettings> {
  @override
  Widget build(BuildContext context) => TvSpinner<bool>(
    label: 'Mouse hover',
    values: const [true, false],
    value: InputMode.hover.value,
    show: (on) => on ? 'On' : 'Off',
    help: 'Turn off to preview with a click.',
    onChanged: (on) => setState(() {
      InputMode.hover.value = on;
      Store.hover = on;
    }),
  );
}

/// What is sent of a finished game, in the words shown beside the switch.
const sharingSends =
    "Sends the game's settings, each move with how long it took and how it was made (touch, mouse, keys, remote or gamepad), who won, "
    "and the app's version, with no name or account.";

/// Whether finished games are sent to Tim (see play.dart), and what is sent.
class SharingSettings extends StatefulWidget {
  /// Called after the choice changes, for what else shows it.
  final VoidCallback? onChanged;
  const SharingSettings({super.key, this.onChanged});
  @override
  State<SharingSettings> createState() => _SharingSettingsState();
}

class _SharingSettingsState extends State<SharingSettings> {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TvSpinner<bool>(
        label: 'Share finished games',
        values: const [false, true],
        value: Store.sharing,
        show: (on) => on ? 'On' : 'Off',
        help: 'With Tim, who makes this game.',
        onChanged: (on) {
          setState(() => Store.sharing = on);
          widget.onChanged?.call();
        },
      ),
      const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 0), child: Text(sharingSends, style: tSmall)),
      const SizedBox(height: 8),
      TvButton('Privacy', onPressed: () => openPrivacy(context)),
    ],
  );
}

class MusicSettings extends StatefulWidget {
  const MusicSettings({super.key});
  @override
  State<MusicSettings> createState() => _MusicSettingsState();
}

class _MusicSettingsState extends State<MusicSettings> {
  @override
  Widget build(BuildContext context) => TvSpinner<bool>(
    label: 'Music',
    values: const [false, true],
    value: Sound.music,
    show: (on) => on ? 'On' : 'Off',
    help: 'Music for moves and victories.',
    onChanged: (on) => setState(() => Sound.setMusic(on)),
  );
}
