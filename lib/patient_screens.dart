// =============================================================================
// TherapyBuddy — patient_screens.dart
// Shared UI widgets and painters + the patient tabs: CoachTab, ProgressTab, ChatTab.
// (Verbatim split of the original single-file lib/main.dart.)
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js' as js;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'app_core.dart';
import 'app_services.dart';
import 'main.dart';

/// Icon size that grows in Senior-Friendly mode.
double tbIcon(BuildContext context, [double base = 22]) =>
    AppScope.of(context).isSeniorMode ? base * 1.3 : base;

// =============================================================================
// SHARED UI BUILDING BLOCKS
// =============================================================================

/// True on phone-sized screens (< 600 logical px wide).
bool isMobileWidth(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

/// Page padding: 12 on phones, 20 on tablets / desktop.
double pagePadFor(BuildContext context) => isMobileWidth(context) ? 12 : 20;

/// Width of a tile placed in a [Wrap] whose available width is [maxWidth].
/// Desktop / tablet: [desktopWidth] (capped to the available width). Phones: two equal columns, and
/// the full width on very narrow (< 360 px) screens.
double responsiveTileWidth(BuildContext context, double maxWidth, double desktopWidth, {double spacing = 14}) {
  final double screen = MediaQuery.sizeOf(context).width;
  if (!maxWidth.isFinite) return desktopWidth;
  if (screen >= 600) return desktopWidth > maxWidth ? maxWidth : desktopWidth;
  if (screen < 360 || maxWidth < 300) return maxWidth;
  return ((maxWidth - spacing) / 2).floorToDouble();
}

class PageScroll extends StatelessWidget {
  const PageScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double pad = pagePadFor(context);
    return SingleChildScrollView(
      // Tabs live in an IndexedStack; opt out of the shared PrimaryScrollController.
      primary: false,
      padding: EdgeInsets.fromLTRB(pad, pad, pad, 32),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1360),
          child: child,
        ),
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: kPanelBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
        boxShadow: kDark
            ? const <BoxShadow>[]
            : const <BoxShadow>[
                BoxShadow(color: Color(0x1A0B3D91), blurRadius: 18, offset: Offset(0, 6)),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Row(
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: kIce, borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: kPrimary, size: tbIcon(context, 22)),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    title!,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: kInk),
                  ),
                ),
                if (trailing != null) ...<Widget>[const SizedBox(width: 8), trailing!],
              ],
            ),
            const SizedBox(height: 16),
          ],
          child,
        ],
      ),
    );
  }
}

class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }
}

class KpiCard extends StatelessWidget {
  const KpiCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.caption,
    this.color = kPrimary,
    this.width = 206,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? caption;
  final Color color;
  final double width;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
      final double w = responsiveTileWidth(context, c.maxWidth, width);
      final bool compact = w < 190;
      return SizedBox(
      width: w,
      child: Container(
        padding: EdgeInsets.all(compact ? 12 : 16),
        decoration: BoxDecoration(
          color: highlight ? kSoftRed : kPanelBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: highlight ? kRed : kBorder, width: highlight ? 2 : 1),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x140B3D91), blurRadius: 12, offset: Offset(0, 4)),
          ],
        ),
        child: Row(
          children: <Widget>[
            Container(
              padding: EdgeInsets.all(compact ? 7 : 10),
              decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: color, size: tbIcon(context, compact ? 20 : 24)),
            ),
            SizedBox(width: compact ? 8 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(value, style: TextStyle(fontSize: compact ? 21 : 24, fontWeight: FontWeight.w900, color: kInk)),
                  Text(label, style: TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w600)),
                  if (caption != null)
                    Text(caption!, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    });
  }
}

class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
      return SizedBox(
      width: responsiveTileWidth(context, c.maxWidth, 150, spacing: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kIce, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: tbIcon(context, 16), color: kPrimary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: kMuted, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: kInk)),
          ],
        ),
      ),
    );
    });
  }
}

class LegendDot extends StatelessWidget {
  const LegendDot({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12, color: kMuted, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

Widget choicePill({
  required String label,
  required bool selected,
  required VoidCallback? onTap,
  bool onDark = false,
}) {
  final Color selectedBg = onDark ? Colors.white : (kDark ? Colors.white : kPrimary);
  final Color selectedFg = onDark ? kNavy : (kDark ? Colors.black : Colors.white);
  final Color idleBg = onDark ? const Color(0x1FFFFFFF) : kPanelBg;
  final Color idleFg = onDark ? Colors.white : kInk;
  final bool disabled = onTap == null;
  return ChoiceChip(
    label: Text(tx(label)),
    selected: selected,
    showCheckmark: false,
    onSelected: disabled ? null : (_) => onTap.call(),
    selectedColor: selectedBg,
    backgroundColor: idleBg,
    disabledColor: kSoft,
    labelStyle: TextStyle(
      color: selected ? selectedFg : (disabled ? const Color(0xFF9CA3AF) : idleFg),
      fontWeight: FontWeight.w700,
      decoration: disabled && !selected ? TextDecoration.lineThrough : null,
    ),
    side: BorderSide(color: selected ? selectedBg : (onDark ? const Color(0x55FFFFFF) : kBorder)),
  );
}

void showTbSnack(BuildContext context, String message,
    {Color color = kNavy, IconData icon = Icons.check_circle, Duration duration = const Duration(seconds: 4)}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: color,
        duration: duration,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Row(
          children: <Widget>[
            Icon(icon, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
}

Future<void> showBadgeDialog(BuildContext context, List<BadgeDef> badges) async {
  await showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return AlertDialog(
        backgroundColor: kPanelBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(tx('🎉 New Badge Unlocked!'), style: TextStyle(fontWeight: FontWeight.w900, color: kInk)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final BadgeDef b in badges)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: <Color>[Color(0xFFFFF7E0), Color(0xFFFFE8B0)]),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFF5B942), width: 2),
                  ),
                  child: Row(
                    children: <Widget>[
                      Text(b.emoji, style: const TextStyle(fontSize: 34)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(tx(b.title), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kInk)),
                            Text(tx(b.description), style: TextStyle(color: kMuted, fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: <Widget>[
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(),
            icon: const Icon(Icons.celebration),
            label: Text(tx('Awesome!')),
          ),
        ],
      );
    },
  );
}

// =============================================================================
// CANVAS HELPERS
// =============================================================================

void paintLabel(
  Canvas canvas,
  String text,
  Offset anchor,
  TextStyle style, {
  TextAlign align = TextAlign.center,
  Color? background,
}) {
  final TextPainter tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  double dx;
  if (align == TextAlign.right) {
    dx = anchor.dx - tp.width;
  } else if (align == TextAlign.left) {
    dx = anchor.dx;
  } else {
    dx = anchor.dx - tp.width / 2;
  }
  final double dy = anchor.dy - tp.height / 2;
  if (background != null) {
    final RRect bg = RRect.fromRectAndRadius(
      Rect.fromLTWH(dx - 8, dy - 4, tp.width + 16, tp.height + 8),
      const Radius.circular(10),
    );
    canvas.drawRRect(bg, Paint()..color = background);
  }
  tp.paint(canvas, Offset(dx, dy));
}

void drawDashedLine(Canvas canvas, Offset from, Offset to, Paint paint, {double dash = 6, double gap = 5}) {
  final Offset delta = to - from;
  final double length = delta.distance;
  if (length <= 0) return;
  final Offset unit = delta / length;
  double travelled = 0;
  while (travelled < length) {
    final double end = travelled + dash > length ? length : travelled + dash;
    canvas.drawLine(from + unit * travelled, from + unit * end, paint);
    travelled += dash + gap;
  }
}

// =============================================================================
// POSE PAINTER (standby preview: dark viewport with skeletal overlay + ghost)
// =============================================================================

class PoseFrame {
  const PoseFrame({
    required this.points,
    required this.bones,
    required this.joint,
    required this.refDir,
    required this.limbDir,
  });

  final Map<String, Offset> points;
  final List<List<String>> bones;
  final String joint;

  /// Goniometer arc: from [refDir] to [limbDir], in screen degrees.
  final double refDir;
  final double limbDir;
}

PoseFrame buildPose(ExerciseKind kind, double angle, Size size) {
  final double s = size.height / 340;
  final double floorY = size.height * 0.9;
  final double cx = size.width * 0.5;

  if (kind == ExerciseKind.knee) {
    // Side view, facing right. angle = knee flexion (0 = standing straight).
    final double f = angle;
    final Offset ankle = Offset(cx - 30 * s, floorY);
    final double shinDir = -90 + f * 0.4;
    final Offset knee = ankle + polar(shinDir, 72 * s);
    final double thighDir = shinDir - f;
    final Offset hip = knee + polar(thighDir, 72 * s);
    final double torsoDir = -90 + f * 0.35;
    final Offset shoulder = hip + polar(torsoDir, 92 * s);
    final Offset head = shoulder + polar(torsoDir, 26 * s);
    final double armDir = 80 - f * 0.85;
    final Offset elbow = shoulder + polar(armDir, 48 * s);
    final Offset hand = elbow + polar(armDir - 6, 44 * s);
    final Offset toe = ankle + Offset(34 * s, 0);
    return PoseFrame(
      points: <String, Offset>{
        'toe': toe, 'ankle': ankle, 'knee': knee, 'hip': hip,
        'shoulder': shoulder, 'head': head, 'elbow': elbow, 'hand': hand,
      },
      bones: const <List<String>>[
        <String>['ankle', 'toe'], <String>['ankle', 'knee'], <String>['knee', 'hip'],
        <String>['hip', 'shoulder'], <String>['shoulder', 'head'],
        <String>['shoulder', 'elbow'], <String>['elbow', 'hand'],
      ],
      joint: 'knee',
      refDir: shinDir,
      limbDir: thighDir,
    );
  } else if (kind == ExerciseKind.shoulder) {
    // Front view. angle = right-arm abduction (0 = arm by the side).
    final double a = angle;
    final Offset pelvis = Offset(cx, floorY - 140 * s);
    final Offset lKnee = Offset(cx - 16 * s, floorY - 70 * s);
    final Offset rKnee = Offset(cx + 16 * s, floorY - 70 * s);
    final Offset lFoot = Offset(cx - 22 * s, floorY);
    final Offset rFoot = Offset(cx + 22 * s, floorY);
    final Offset neck = Offset(cx, pelvis.dy - 92 * s);
    final Offset head = neck + Offset(0, -24 * s);
    final Offset rSh = neck + Offset(32 * s, 6 * s);
    final Offset lSh = neck + Offset(-32 * s, 6 * s);
    final Offset rEl = rSh + polar(90 - a, 50 * s);
    final Offset rHand = rEl + polar(90 - a, 46 * s);
    final Offset lEl = lSh + polar(90 + a, 50 * s);
    final Offset lHand = lEl + polar(90 + a, 46 * s);
    return PoseFrame(
      points: <String, Offset>{
        'lFoot': lFoot, 'rFoot': rFoot, 'lKnee': lKnee, 'rKnee': rKnee, 'pelvis': pelvis,
        'neck': neck, 'head': head, 'lSh': lSh, 'rSh': rSh, 'lEl': lEl, 'rEl': rEl,
        'lHand': lHand, 'rHand': rHand,
      },
      bones: const <List<String>>[
        <String>['lFoot', 'lKnee'], <String>['lKnee', 'pelvis'], <String>['rFoot', 'rKnee'],
        <String>['rKnee', 'pelvis'], <String>['pelvis', 'neck'], <String>['neck', 'head'],
        <String>['lSh', 'rSh'], <String>['rSh', 'rEl'], <String>['rEl', 'rHand'],
        <String>['lSh', 'lEl'], <String>['lEl', 'lHand'],
      ],
      joint: 'rSh',
      refDir: 90,
      limbDir: 90 - a,
    );
  } else if (kind == ExerciseKind.elbow) {
    // Side view. angle = elbow flexion (0 = arm straight down).
    final double a = angle;
    final Offset foot = Offset(cx - 20 * s, floorY);
    final Offset toe = foot + Offset(30 * s, 0);
    final Offset knee = Offset(cx - 20 * s, floorY - 70 * s);
    final Offset hip = Offset(cx - 20 * s, floorY - 140 * s);
    final Offset shoulder = hip + Offset(0, -92 * s);
    final Offset head = shoulder + Offset(4 * s, -26 * s);
    final Offset elbow = shoulder + polar(90, 52 * s);
    final Offset hand = elbow + polar(90 - a, 48 * s);
    return PoseFrame(
      points: <String, Offset>{
        'toe': toe, 'foot': foot, 'knee': knee, 'hip': hip,
        'shoulder': shoulder, 'head': head, 'elbow': elbow, 'hand': hand,
      },
      bones: const <List<String>>[
        <String>['foot', 'toe'], <String>['foot', 'knee'], <String>['knee', 'hip'],
        <String>['hip', 'shoulder'], <String>['shoulder', 'head'],
        <String>['shoulder', 'elbow'], <String>['elbow', 'hand'],
      ],
      joint: 'elbow',
      refDir: 90,
      limbDir: 90 - a,
    );
  } else if (kind == ExerciseKind.spine) {
    // Side view. angle = hip–trunk angle (130 = flexed forward, 180 = upright).
    final double a = angle;
    final Offset foot = Offset(cx - 30 * s, floorY);
    final Offset toe = foot + Offset(30 * s, 0);
    final Offset knee = Offset(cx - 26 * s, floorY - 70 * s);
    final Offset hip = Offset(cx - 30 * s, floorY - 140 * s);
    final double torsoDir = 90 - a;
    final Offset shoulder = hip + polar(torsoDir, 92 * s);
    final Offset head = shoulder + polar(torsoDir, 26 * s);
    final Offset elbow = shoulder + polar(100, 48 * s);
    final Offset hand = elbow + polar(95, 44 * s);
    return PoseFrame(
      points: <String, Offset>{
        'toe': toe, 'foot': foot, 'knee': knee, 'hip': hip,
        'shoulder': shoulder, 'head': head, 'elbow': elbow, 'hand': hand,
      },
      bones: const <List<String>>[
        <String>['foot', 'toe'], <String>['foot', 'knee'], <String>['knee', 'hip'],
        <String>['hip', 'shoulder'], <String>['shoulder', 'head'],
        <String>['shoulder', 'elbow'], <String>['elbow', 'hand'],
      ],
      joint: 'hip',
      refDir: 90,
      limbDir: torsoDir,
    );
  } else if (kind == ExerciseKind.hand) {
    // Side view of one hand, fingers pointing right. angle = finger flexion (0 = flat open hand, larger =
    // fingers curling toward the palm). The 'head' point is the palm centre (drawn as a ring).
    final double a = clampD(angle, 0, 180);
    final double midY = size.height * 0.46;
    final Offset forearm = Offset(cx - 150 * s, midY + 6 * s);
    final Offset wrist = Offset(cx - 90 * s, midY);
    final Offset palm = wrist + Offset(40 * s, 0);
    final Offset mcp = wrist + Offset(80 * s, 0);
    final double d1 = a * 0.40;
    final double d2 = a * 0.75;
    final Offset pip = mcp + polar(d1, 46 * s);
    final Offset dip = pip + polar(d2, 30 * s);
    final Offset tip = dip + polar(a, 24 * s);
    final Offset thumbBase = wrist + Offset(26 * s, -6 * s);
    final Offset thumbTip = thumbBase + polar(-55 + a * 0.2, 44 * s);
    return PoseFrame(
      points: <String, Offset>{
        'forearm': forearm, 'wrist': wrist, 'head': palm, 'mcp': mcp, 'pip': pip, 'dip': dip, 'tip': tip,
        'thumbBase': thumbBase, 'thumbTip': thumbTip,
      },
      bones: const <List<String>>[
        <String>['forearm', 'wrist'], <String>['wrist', 'mcp'], <String>['mcp', 'pip'], <String>['pip', 'dip'],
        <String>['dip', 'tip'], <String>['wrist', 'thumbBase'], <String>['thumbBase', 'thumbTip'],
      ],
      joint: 'mcp',
      refDir: 0,
      limbDir: a,
    );
  } else {
    // Front view (neck). angle = lateral cervical tilt (0 = head upright, positive = tilt toward the
    // person's right shoulder / screen right). Head pivots about the base of the neck.
    final double a = angle;
    final Offset pelvis = Offset(cx, floorY - 120 * s);
    final Offset lHip = pelvis + Offset(-18 * s, 0);
    final Offset rHip = pelvis + Offset(18 * s, 0);
    final Offset neck = Offset(cx, pelvis.dy - 112 * s);
    final Offset lSh = neck + Offset(-48 * s, 6 * s);
    final Offset rSh = neck + Offset(48 * s, 6 * s);
    final Offset lEl = lSh + Offset(-6 * s, 52 * s);
    final Offset rEl = rSh + Offset(6 * s, 52 * s);
    final Offset lHand = lEl + Offset(-4 * s, 46 * s);
    final Offset rHand = rEl + Offset(4 * s, 46 * s);
    final double headDir = -90 + a;
    final Offset head = neck + polar(headDir, 44 * s);
    return PoseFrame(
      points: <String, Offset>{
        'lHip': lHip, 'rHip': rHip, 'pelvis': pelvis, 'neck': neck, 'head': head,
        'lSh': lSh, 'rSh': rSh, 'lEl': lEl, 'rEl': rEl, 'lHand': lHand, 'rHand': rHand,
      },
      bones: const <List<String>>[
        <String>['lHip', 'rHip'], <String>['pelvis', 'neck'], <String>['neck', 'head'],
        <String>['lSh', 'rSh'], <String>['lSh', 'lHip'], <String>['rSh', 'rHip'],
        <String>['lSh', 'lEl'], <String>['lEl', 'lHand'], <String>['rSh', 'rEl'], <String>['rEl', 'rHand'],
      ],
      joint: 'neck',
      refDir: -90,
      limbDir: headDir,
    );
  }
}

class PosePainter extends CustomPainter {
  PosePainter({
    required this.kind,
    required this.angle,
    required this.target,
    required this.statusColor,
    required this.scan,
  });

  final ExerciseKind kind;
  final double angle;
  final double target;
  final Color statusColor;

  /// Scan-line progress (0..1); negative to hide it.
  final double scan;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.2),
          radius: 1.1,
          colors: <Color>[Color(0xFF17253D), Color(0xFF060B16)],
        ).createShader(rect),
    );

    // Grid
    final Paint grid = Paint()
      ..color = const Color(0x12FFFFFF)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    // Viewfinder corner brackets
    final Paint bracket = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    const double m = 18;
    const double l = 26;
    final double w = size.width;
    final double h = size.height;
    canvas.drawLine(const Offset(m, m), const Offset(m + l, m), bracket);
    canvas.drawLine(const Offset(m, m), const Offset(m, m + l), bracket);
    canvas.drawLine(Offset(w - m, m), Offset(w - m - l, m), bracket);
    canvas.drawLine(Offset(w - m, m), Offset(w - m, m + l), bracket);
    canvas.drawLine(Offset(m, h - m), Offset(m + l, h - m), bracket);
    canvas.drawLine(Offset(m, h - m), Offset(m, h - m - l), bracket);
    canvas.drawLine(Offset(w - m, h - m), Offset(w - m - l, h - m), bracket);
    canvas.drawLine(Offset(w - m, h - m), Offset(w - m, h - m - l), bracket);

    final double s = size.height / 340;
    final double floorY = size.height * 0.9;
    canvas.drawLine(
      Offset(size.width * 0.15, floorY + 4 * s),
      Offset(size.width * 0.85, floorY + 4 * s),
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..strokeWidth = 2,
    );

    // Target "ghost" pose
    _drawSkeleton(canvas, buildPose(kind, target, size), s, ghost: true);

    // Live pose
    final PoseFrame pose = buildPose(kind, angle, size);
    _drawSkeleton(canvas, pose, s, ghost: false);
    _drawGoniometer(canvas, pose, s);

    // Scan line
    if (scan >= 0) {
      final double y = size.height * ((scan * 2) % 1.0);
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 2), Paint()..color = statusColor.withAlpha(80));
    }
  }

  void _drawSkeleton(Canvas canvas, PoseFrame pose, double s, {required bool ghost}) {
    final Paint glow = Paint()
      ..color = statusColor.withAlpha(70)
      ..strokeWidth = 16 * s
      ..strokeCap = StrokeCap.round;
    final Paint bone = Paint()
      ..color = ghost ? const Color(0x4D22C55E) : const Color(0xFFE8EEF8)
      ..strokeWidth = (ghost ? 6 : 7) * s
      ..strokeCap = StrokeCap.round;

    for (final List<String> b in pose.bones) {
      final Offset a = pose.points[b[0]]!;
      final Offset c = pose.points[b[1]]!;
      if (!ghost) {
        canvas.drawLine(a, c, glow);
      }
      canvas.drawLine(a, c, bone);
    }

    final Offset head = pose.points['head']!;
    if (ghost) {
      canvas.drawCircle(
        head,
        15 * s,
        Paint()
          ..color = const Color(0x4D22C55E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * s,
      );
      return;
    }
    canvas.drawCircle(head, 18 * s, Paint()..color = statusColor.withAlpha(60));
    canvas.drawCircle(head, 15 * s, Paint()..color = const Color(0xFF1E293B));
    canvas.drawCircle(
      head,
      15 * s,
      Paint()
        ..color = const Color(0xFFE8EEF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * s,
    );

    final Paint landmark = Paint()..color = kCyan;
    pose.points.forEach((String key, Offset p) {
      if (key != 'head') {
        canvas.drawCircle(p, 4.5 * s, landmark);
      }
    });
  }

  void _drawGoniometer(Canvas canvas, PoseFrame pose, double s) {
    final Offset j = pose.points[pose.joint]!;
    final double r = 36 * s;
    final double sweep = pose.limbDir - pose.refDir;

    drawDashedLine(
      canvas,
      j,
      j + polar(pose.refDir, 72 * s),
      Paint()
        ..color = const Color(0x99FFFFFF)
        ..strokeWidth = 2,
    );

    final Rect arcRect = Rect.fromCircle(center: j, radius: r);
    canvas.drawArc(arcRect, degToRad(pose.refDir), degToRad(sweep), true, Paint()..color = statusColor.withAlpha(60));
    canvas.drawArc(
      arcRect,
      degToRad(pose.refDir),
      degToRad(sweep),
      false,
      Paint()
        ..color = statusColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * s,
    );
    canvas.drawCircle(j, 9 * s, Paint()..color = statusColor);
    canvas.drawCircle(
      j,
      9 * s,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final Offset labelPos = j + polar(pose.refDir + sweep / 2, r + 26 * s);
    paintLabel(
      canvas,
      '${angle.round()}°',
      labelPos,
      TextStyle(color: Colors.white, fontSize: clampD(15 * s, 11, 22), fontWeight: FontWeight.w800),
      background: statusColor.withAlpha(220),
    );
  }

  @override
  bool shouldRepaint(covariant PosePainter oldDelegate) =>
      oldDelegate.angle != angle ||
      oldDelegate.kind != kind ||
      oldDelegate.statusColor != statusColor ||
      oldDelegate.scan != scan ||
      oldDelegate.target != target;
}

/// Circular arc gauge around the live angle readout: fills from rest toward the target
/// marker and turns green inside target ± tolerance.
class AngleGaugePainter extends CustomPainter {
  AngleGaugePainter({
    required this.angle,
    required this.rest,
    required this.target,
    required this.tolerance,
  });

  final double angle;
  final double rest;
  final double target;
  final double tolerance;

  static const double startDeg = 135;
  static const double sweepDeg = 270;

  double get _scaleMax => target + tolerance * 2;

  double _frac(double a) {
    final double span = _scaleMax - rest;
    if (span <= 0) return 0;
    return clampD((a - rest) / span, 0, 1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = (size.width < size.height ? size.width : size.height) / 2 - 7;
    final Rect rect = Rect.fromCircle(center: c, radius: r);
    final bool inZone = (angle - target).abs() <= tolerance;
    final Color fillColor = inZone ? kGreenBright : (angle > target + tolerance ? kRedBright : kCyan);

    // Track
    canvas.drawArc(
      rect,
      degToRad(startDeg),
      degToRad(sweepDeg),
      false,
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );

    // Target ± tolerance zone
    final double zStart = _frac(target - tolerance);
    final double zEnd = _frac(target + tolerance);
    canvas.drawArc(
      rect,
      degToRad(startDeg + sweepDeg * zStart),
      degToRad(sweepDeg * (zEnd - zStart)),
      false,
      Paint()
        ..color = kGreenBright.withAlpha(110)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );

    // Live fill
    final double f = _frac(angle);
    if (f > 0.001) {
      canvas.drawArc(
        rect,
        degToRad(startDeg),
        degToRad(sweepDeg * f),
        false,
        Paint()
          ..color = fillColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      );
    }

    // Target marker
    final double tDeg = startDeg + sweepDeg * _frac(target);
    canvas.drawLine(
      c + polar(tDeg, r - 8),
      c + polar(tDeg, r + 6),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant AngleGaugePainter old) =>
      old.angle != angle || old.rest != rest || old.target != target || old.tolerance != tolerance;
}


// =============================================================================
// PATIENT TAB 1 — AI CAMERA COACH (REAL MEDIAPIPE TRACKING), REAL VOICE COACH
// (flutter_tts), TIMERS & PAIN TRACKER
// =============================================================================

class CoachTab extends StatefulWidget {
  /// [isActive] is false while another HomeShell tab is selected (the tabs live in an IndexedStack, so
  /// this widget stays mounted): the camera and microphone are then switched off automatically.
  const CoachTab({super.key, this.isActive = true});

  final bool isActive;

  @override
  State<CoachTab> createState() => _CoachTabState();
}

class _CoachTabState extends State<CoachTab> {
  static const int pollMs = 100;
  static const List<int> restOptions = <int>[30, 60, 90];

  // Rep detection thresholds, as a fraction of the (rest → target) range.
  static const double startFrac = 0.25; // leaving the rest position
  static const double returnFrac = 0.15; // back at rest → rep complete
  static const double minPeakFrac = 0.55; // smaller movements are not counted
  static const double smoothing = 0.25; // exponential smoothing of raw angles
  // Isometric hold = prescribed holdSeconds (default 2 s, 0 = none): see _holdSecs.
  static const List<String> _countEn = <String>['One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten'];
  static const List<String> _countAr = <String>['واحد', 'اتنين', 'تلاتة', 'اربعة', 'خمسة', 'ستة', 'سبعة', 'تمانية', 'تسعة', 'عشرة'];
  static const int minRepMs = 1500; // reps faster than this are not optimal

  // Exercise / live tracking
  int _exIndex = kExercises.indexWhere((ExerciseDef e) => e.id == 'knee') < 0
      ? 0
      : kExercises.indexWhere((ExerciseDef e) => e.id == 'knee');
  Timer? _poseTimer;
  bool _running = false;
  bool _connecting = false;
  int _startToken = 0;
  bool _personVisible = false;
  bool _hasReading = false;
  int _lostFrames = 0;
  DateTime _lastLostCue = DateTime.fromMillisecondsSinceEpoch(0);

  double _angle = 0;
  bool _repActive = false;
  double _repPeakAngle = 0;
  double _repPeakFrac = 0;
  bool _goodCued = false;
  bool _warnedOver = false;
  bool _warnedUnder = false;
  bool? _status;
  String? _correction;
  int _reps = 0;
  int _goodReps = 0;
  final List<double> _peaks = <double>[];
  double? _lastPeak;

  // Voice coach (real speech through flutter_tts)
  final FlutterTts _tts = FlutterTts();
  bool _voiceOn = true;
  String _coachMsg = '';
  final List<String> _coachLog = <String>[];

  // Rest timer & reminders
  int _restTotal = 60;
  int _restLeft = 60;
  bool _restRunning = false;
  Timer? _restTimer;
  final Set<int> _mutedReminders = <int>{};

  // Pain tracker
  double _pain = 3;
  final Set<String> _symptoms = <String>{};
  bool _saving = false;

  // Post-session difficulty rating (feeds the Adaptive Plan Engine)
  String _difficulty = kDiffJustRight;

  // Real-time audio cues: mid-rep stall nudge + spoken isometric-hold countdown
  double _stallAnchorAngle = 0;
  DateTime? _stallAnchorAt;
  DateTime _lastStallCueAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _holdCountSpoken = 0; // 0 = nothing spoken yet, 1 = "One" spoken, 2 = "Two" spoken

  // Hold countdown / tempo guard
  DateTime? _holdStart;
  bool _repHeld = false;
  DateTime? _repStartAt;

  // Dosage safety (hard ROM ceiling) + sets
  bool _repUnsafe = false;
  DateTime? _safetyFlashUntil;
  int _setsDone = 0;

  // Pain-to-angle mapping (painful arc) for the current set
  final List<double> _painAngles = <double>[];
  DateTime _lastPainMarkAt = DateTime.fromMillisecondsSinceEpoch(0);

  // Healthy-side baseline recording (Limb Symmetry Index)
  bool _baselineMode = false;

  // Camera framing + active side (from web/index.html)
  String _framing = 'ok';
  String _activeSide = '';

  // Library joint filter
  String _jointFilter = 'All';

  // Pain-adaptive safety (voice / head-nod / tap confirmation)
  bool _painAdaptDismissed = false;
  int? _queuedEasier;
  Timer? _assistTimer;
  bool _adaptListening = false;
  bool _adaptArabic = false;
  int _assistTicks = 0;

  // Two-way voice coach ("Talk to Coach")
  bool _talking = false; // true while the hands-free coach session is on (continuous listening)
  // Hands-free Voice Coach is English-only: speech recognition stays locked to 'en' (en-US).
  String _micLang = 'en';
  final List<Map<String, dynamic>> _coachHistory = <Map<String, dynamic>>[]; // short multi-turn memory for the voice coach
  String _lastHeardNorm = '';
  DateTime _lastHeardAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _voiceActivity = '';
  String _voiceInterim = '';
  String _lastVoiceErr = '';
  Map<String, String>? _arVoice;
  Map<String, String>? _enVoice;
  bool _asking = false;
  String _heard = '';
  DateTime? _painCheckUntil;
  bool _painAskedThisRep = false;
  DateTime _muteMicUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _ttsToken = 0;
  String? _pendingQuestion;
  // 0.75 s speech accumulation buffer: long sentences arrive in chunks and are asked as ONE question.
  String _speechBuffer = '';
  Timer? _speechDebounce;
  int _speechRearms = 0;
  // Client-side AI rate limit (min 2.5 s between AI calls).
  DateTime _lastAiCallAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _aiCooldownTimer;

  /// Publishes the active joint so web/index.html draws the on-body goniometer arc on it.
  void _publishActiveKind() {
    try {
      js.context['activeExerciseKind'] = _ex.kind.name;
    } catch (_) {}
  }

  ExerciseDef get _ex => _rx(kExercises[_exIndex]);

  /// Applies the therapist-prescribed target angle (if any) to [e].
  ExerciseDef _rx(ExerciseDef e) {
    RehabRx? rx;
    try {
      rx = ProfileScope.read(context).rehabPlan[e.id];
    } catch (_) {}
    final double? t = rx?.target;
    if (t == null) return e;
    final double lo = e.rest > 0 ? e.rest + 5 : 5;
    return e.withTarget(clampD(t, lo, 180));
  }

  bool _isPrescribed(String exerciseId) {
    try {
      return ProfileScope.read(context).rehabPlan.containsKey(exerciseId);
    } catch (_) {
      return false;
    }
  }

  RehabRx? get _plan {
    try {
      return ProfileScope.read(context).rehabPlan[kExercises[_exIndex].id];
    } catch (_) {
      return null;
    }
  }

  /// Prescribed isometric hold in seconds (0 = no hold required, default 2).
  int get _holdSecs => clampI(_plan?.holdSeconds ?? kDefaultHoldSeconds, 0, 10);
  int get _holdMsReq => _holdSecs * 1000;

  /// Prescribed hard ROM ceiling (only meaningful above the target angle).
  double? get _maxSafe {
    final double? m = _plan?.maxSafeAngle;
    return (m != null && m > _ex.target) ? m : null;
  }

  bool get _safetyBannerActive => _running && _safetyFlashUntil != null && DateTime.now().isBefore(_safetyFlashUntil!);

  String _holdPhrase({required bool optimal}) {
    final int n = _holdSecs;
    final String en = n == 1 ? '1 second' : '$n seconds';
    final String ar = n == 1 ? 'ثانية واحدة' : (n == 2 ? 'ثانيتين' : '$n ثوانٍ');
    if (n == 2) {
      return optimal
          ? tx('Hold the position for the full 2 seconds to count this rep as optimal.')
          : tx('Hold the position for the full 2 seconds.');
    }
    return optimal
        ? trG('Hold the position for the full $en to count this rep as optimal.', 'ثبّت الوضع لمدة $ar كاملة ليُحتسب هذا التكرار مثالياً.')
        : trG('Hold the position for the full $en.', 'ثبّت الوضع لمدة $ar كاملة.');
  }

  /// Reps per set for the current exercise (therapist-prescribed, default 10; 3 while recording the healthy side).
  int get _targetReps {
    if (_baselineMode) return 3;
    int? r;
    try {
      r = ProfileScope.read(context).rehabPlan[kExercises[_exIndex].id]?.reps;
    } catch (_) {}
    return clampI(r ?? 10, 1, 50);
  }

  @override
  void initState() {
    super.initState();
    _angle = _ex.rest;
    _publishActiveKind();
    _assistTimer = Timer.periodic(const Duration(milliseconds: 300), (Timer t) => _assistPoll());
    _initTts();
    final String first = ProfileScope.read(context).firstName;
    _say(txf('Hi {0}! Pick an exercise and press Start Set — I will coach your form in real time with your webcam.', <Object?>[first]),
        speak: false);
  }

  @override
  void didUpdateWidget(CoachTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      // Deferred: never call setState / platform code from inside the build phase.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.isActive) _onTabHidden();
      });
    }
  }

  /// The user switched to Progress / Rehab Chat: release the camera and microphone and silence the coach.
  void _onTabHidden() {
    _stopSpeaking();
    _clearSpeechBuffer();
    _adaptListening = false;
    stopSpeechSafe();
    if (_running || _connecting) {
      _pause(silent: true);
    }
    if (_talking) {
      setState(() {
        _talking = false;
        _voiceActivity = '';
        _voiceInterim = '';
      });
    }
  }

  @override
  void dispose() {
    _startToken++;
    _poseTimer?.cancel();
    _restTimer?.cancel();
    _assistTimer?.cancel();
    _speechDebounce?.cancel();
    _aiCooldownTimer?.cancel();
    if (_adaptListening) {
      stopSpeechSafe();
    }
    if (_running) {
      stopMediaPipeSafe();
    }
    try {
      _tts.stop();
    } catch (_) {}
    browserSpeechCancel();
    _ttsToken++;
    pauseSpeechForTtsSafe(false);
    super.dispose();
  }

  // ------------------------------------------------------------------ coach
  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.9);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
    } catch (_) {}
    // Pick the best installed voices once: Egyptian Arabic first, then any Arabic; US/GB English.
    try {
      final dynamic raw = await _tts.getVoices;
      if (raw is List) {
        Map<String, String>? pick(bool Function(String loc, String name) ok, List<String> prefer) {
          for (final String pref in prefer) {
            for (final dynamic v in raw) {
              if (v is Map) {
                final String loc = (v['locale'] ?? '').toString().replaceAll('_', '-');
                final String name = (v['name'] ?? '').toString();
                if (ok(loc, name) && loc.toLowerCase().startsWith(pref)) {
                  return <String, String>{'name': name, 'locale': (v['locale'] ?? loc).toString()};
                }
              }
            }
          }
          return null;
        }

        _arVoice = pick((String l, String n) => l.toLowerCase().startsWith('ar'), <String>['ar-eg', 'ar-sa', 'ar']);
        _enVoice = pick((String l, String n) => l.toLowerCase().startsWith('en'), <String>['en-us', 'en-gb', 'en']);
      }
    } catch (_) {}
  }

  void _stopSpeakingSilently() {
    try {
      _tts.stop();
    } catch (_) {}
    browserSpeechCancel();
  }

  /// Stops the coach's speech immediately and lets the microphone resume.
  void _stopSpeaking() {
    _ttsToken++;
    try {
      _tts.stop();
    } catch (_) {}
    browserSpeechCancel();
    pauseSpeechForTtsSafe(false);
  }

  /// Finds the best installed Arabic voice (ar-EG, ar-SA, ar-AE, 'Google العربية', Microsoft, then any 'ar').
  bool _arVoiceRetried = false;

  Future<Map<String, String>?> _findArabicVoice() async {
    try {
      final dynamic raw = await _tts.getVoices;
      if (raw is! List) return _arVoice;
      Map<String, String>? best;
      int bestScore = -1;
      for (final dynamic v in raw) {
        if (v is! Map) continue;
        final String rawLoc = (v['locale'] ?? '').toString();
        final String loc = rawLoc.replaceAll('_', '-').toLowerCase();
        final String name = (v['name'] ?? '').toString();
        final bool arabic = loc.startsWith('ar') || name.contains('العربية') || name.toLowerCase().contains('arabic');
        if (!arabic) continue;
        int score = 1;
        if (loc.startsWith('ar-eg')) {
          score = 100;
        } else if (loc.startsWith('ar-sa')) {
          score = 90;
        } else if (loc.startsWith('ar-ae')) {
          score = 80;
        } else if (name.contains('Google العربية') || name.contains('Google Arabic')) {
          score = 70;
        } else if (name.contains('Microsoft')) {
          score = 60;
        }
        if (score > bestScore) {
          bestScore = score;
          best = <String, String>{'name': name, 'locale': rawLoc.isEmpty ? 'ar-EG' : rawLoc};
        }
      }
      if (best != null) {
        _arVoice = best;
        return best;
      }
      // Voices load asynchronously in Chrome / Edge: the very first lookup can be empty. Retry once.
      if (!_arVoiceRetried) {
        _arVoiceRetried = true;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        return _findArabicVoice();
      }
      return null;
    } catch (e) {
      debugPrint('[TherapyBuddy] voice lookup failed: $e');
      return _arVoice;
    }
  }

  /// Speaks [text] aloud. [interrupt] = false queues it after the current phrase.
  /// Arabic uses an installed Arabic voice via flutter_tts, otherwise window.speechSynthesis (ar-EG).
  /// The microphone is paused while speaking and always resumed afterwards.
  Future<void> _speak(String text, {bool interrupt = true}) async {
    if (!_voiceOn) return;
    final bool isArabicText = RegExp(r'[\u0600-\u06FF]').hasMatch(text); // ANY Arabic character
    final String clean = text
        .replaceAll('°', isArabicText ? tx(' درجة') : tx(' degrees'))
        .replaceAll('—', ',')
        .replaceAll(RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}“”]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return;
    // Keep the microphone from transcribing the coach's own voice.
    _muteMicUntil = DateTime.now().add(Duration(milliseconds: 500 + clean.length * 70));
    final int myToken = ++_ttsToken;
    pauseSpeechForTtsSafe(true);
    // Fallback: guarantee the microphone resumes even if the browser never fires the completion event.
    Future<void>.delayed(Duration(milliseconds: 1500 + clean.length * 90), () {
      if (myToken == _ttsToken) pauseSpeechForTtsSafe(false);
    });
    try {
      if (interrupt) {
        try {
          await _tts.stop();
        } catch (_) {}
        browserSpeechCancel();
      }
      if (isArabicText) {
        final Map<String, String>? arVoice = await _findArabicVoice();
        if (arVoice != null) {
          try {
            await _tts.setLanguage(arVoice['locale'] ?? 'ar-EG');
            await _tts.setVoice(arVoice);
            _tts.setCompletionHandler(() {
              if (myToken == _ttsToken) pauseSpeechForTtsSafe(false);
            });
            await _tts.speak(clean);
            return;
          } catch (e) {
            debugPrint('[TherapyBuddy] flutter_tts Arabic failed, using browser speech: $e');
          }
        }
        // No Arabic voice in flutter_tts (or it failed): speak through the browser's Web Speech API.
        try {
          final bool spoke = await browserSpeak(clean, 'ar-EG');
          if (!spoke) debugPrint('[TherapyBuddy] no Arabic speech voice available in this browser');
        } finally {
          // The microphone must never stay muted.
          if (myToken == _ttsToken) pauseSpeechForTtsSafe(false);
        }
        return;
      }
      await _tts.setLanguage('en-US');
      final Map<String, String>? voice = _enVoice;
      if (voice != null) {
        try {
          await _tts.setVoice(voice);
        } catch (_) {}
      }
      _tts.setCompletionHandler(() {
        if (myToken == _ttsToken) pauseSpeechForTtsSafe(false);
      });
      await _tts.speak(clean);
    } catch (e) {
      debugPrint('[TherapyBuddy] speak failed: $e');
      // flutter_tts can fail on some web browsers: try the native Web Speech API before giving up.
      final bool spoke = await browserSpeak(clean, isArabicText ? 'ar-EG' : 'en-US');
      if (!spoke || myToken == _ttsToken) pauseSpeechForTtsSafe(false);
    }
  }

  void _say(String message, {bool speak = true}) {
    _coachMsg = message;
    _coachLog.insert(0, message);
    if (_coachLog.length > 5) {
      _coachLog.removeLast();
    }
    if (speak) {
      _speak(message);
    }
  }

  // ------------------------------------------------------ live pose tracking
  void _resetTracking() {
    _repActive = false;
    _repPeakFrac = 0;
    _goodCued = false;
    _warnedOver = false;
    _warnedUnder = false;
    _status = null;
    _correction = null;
    _hasReading = false;
    _personVisible = false;
    _lostFrames = 0;
    _holdStart = null;
    _repHeld = false;
    _repStartAt = null;
    _painAskedThisRep = false;
    _painCheckUntil = null;
    _repUnsafe = false;
    _safetyFlashUntil = null;
  }

  /// Converts the script's raw angle to this app's convention. web/index.html already
  /// reports standardized flexion angles (0° = straight for knee/elbow, shoulder =
  /// abduction, spine = hip–trunk angle, neck = lateral tilt), so no inversion is needed.
  double _toAppAngle(ExerciseDef ex, double raw) {
    if (ex.kind == ExerciseKind.neck) {
      return clampD(raw.abs(), 0, 180); // lateral tilt: direction does not matter
    }
    return clampD(raw, 0, 180);
  }

  /// Waits for the HtmlElementView to be mounted, then starts MediaPipe.
  /// Returns an error message, or null on success.
  Future<String?> _launchCamera() async {
    if (!mediaPipeAvailable) {
      return 'MediaPipe is not loaded — check the scripts in web/index.html.';
    }
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 4));
    while (html.document.getElementById(kVideoElementId) == null ||
        html.document.getElementById(kCanvasElementId) == null) {
      if (DateTime.now().isAfter(deadline)) {
        return 'Camera view did not initialise. Please try again.';
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return 'cancelled';
    }
    try {
      js.context.callMethod('startMediaPipe', <dynamic>[kVideoElementId, kCanvasElementId]);
    } catch (e) {
      debugPrint('[TherapyBuddy] camera start failed: $e');
      return trG('Could not start the camera. Check camera permission and try again.',
          'تعذر تشغيل الكاميرا. تحقق من إذن الكاميرا وحاول مرة أخرى.');
    }
    return null;
  }

  Future<void> _start() async {
    unlockAudioPlayback(); // user gesture: lets the Arabic TTS audio fallback play later without autoplay blocking
    if (_reps >= _targetReps) {
      _resetSet(silent: true);
    }
    _poseTimer?.cancel();
    _publishActiveKind();
    final int token = ++_startToken;
    setState(() {
      _running = true;
      _connecting = true;
      _resetTracking();
      _say(_reps == 0
          ? txf("Let's begin {0}. {1} Target: {2}°. Allow camera access if asked.", <Object?>[_ex.nameL, _ex.setupCueL, _ex.target.round()])
          : txf('Resuming your set — rep {0} of {1}.', <Object?>[_reps + 1, _targetReps]));
    });

    final String? error = await _launchCamera();
    if (!mounted || token != _startToken) {
      // Paused / reset / switched exercise while the camera was starting.
      if (mounted && error == null) stopMediaPipeSafe();
      return;
    }
    if (error != null) {
      stopMediaPipeSafe();
      setState(() {
        _running = false;
        _connecting = false;
        _say(txf('Camera unavailable. {0}', <Object?>[error]));
      });
      showTbSnack(context, error, color: kRed, icon: Icons.videocam_off);
      return;
    }
    setState(() {
      _connecting = false;
      _say(tx('Camera is live. Stand 2–3 metres back so your whole body is visible, then start moving.'));
    });
    _poseTimer = Timer.periodic(const Duration(milliseconds: pollMs), (Timer t) => _poll());
  }

  void _pause({bool silent = false}) {
    _startToken++;
    _poseTimer?.cancel();
    stopMediaPipeSafe();
    setState(() {
      _running = false;
      _connecting = false;
      _repActive = false;
      _say(tx('Paused. Take a breath — press Resume Set when you are ready.'), speak: !silent);
    });
  }

  void _resetSet({bool silent = false}) {
    _startToken++;
    _poseTimer?.cancel();
    if (_running) {
      stopMediaPipeSafe();
    }
    setState(() {
      _running = false;
      _connecting = false;
      _angle = _ex.rest;
      _reps = 0;
      _goodReps = 0;
      _peaks.clear();
      _lastPeak = null;
      _painAngles.clear();
      _baselineMode = false;
      _resetTracking();
      if (!silent) {
        _say(tx('Set reset. Ready when you are.'));
      }
    });
  }

  /// Called every [pollMs] ms: reads window.liveAngles and updates the set.
  void _poll() {
    if (!mounted || !_running) return;
    final ExerciseDef ex = _ex;
    final double? raw = readLiveAngle(ex.kind);
    setState(() {
      _framing = readFramingStatus();
      _activeSide = readActiveSide();
      if (raw == null) {
        _handlePersonLost();
        return;
      }
      _lostFrames = 0;
      _personVisible = true;
      final double a = _toAppAngle(ex, raw);
      _angle = _hasReading ? _angle + (a - _angle) * smoothing : a;
      _hasReading = true;
      _processAngle(ex);
    });
  }

  void _handlePersonLost() {
    _lostFrames += 1;
    if (_lostFrames < 8) return; // ignore brief detection dropouts (< 0.8 s)
    _personVisible = false;
    _repActive = false;
    _holdStart = null;
    _holdCountSpoken = 0;
    _stallAnchorAt = null;
    final DateTime now = DateTime.now();
    if (now.difference(_lastLostCue).inSeconds >= 6) {
      _lastLostCue = now;
      _say(tx("I can't see you — step back so your whole body is in the frame and face the camera side-on or front-on."));
    }
  }

  /// Rep state machine + real-time form correction.
  void _processAngle(ExerciseDef ex) {
    final double range = ex.target - ex.rest;
    final double frac = (_angle - ex.rest) / range;
    // Healthy-side baseline recording needs neither a hold nor form coaching.
    final int holdMsReq = _baselineMode ? 0 : _holdMsReq;

    if (!_repActive) {
      if (frac >= startFrac) {
        _repActive = true;
        _repStartAt = DateTime.now();
        _painAskedThisRep = false;
        _holdStart = null;
        _holdCountSpoken = 0;
        _stallAnchorAt = null;
        _repHeld = false;
        _repUnsafe = false;
        _repPeakAngle = _angle;
        _repPeakFrac = frac;
        _goodCued = false;
        _warnedOver = false;
        _warnedUnder = false;
        _status = null;
        _correction = null;
      }
      return;
    }

    if (frac > _repPeakFrac) {
      _repPeakFrac = frac;
      _repPeakAngle = _angle;
    }

    // ---- hard ROM ceiling prescribed by the therapist: stop cue + the rep is marked unsafe ----
    final double? maxSafe = _baselineMode ? null : _maxSafe;
    if (maxSafe != null && _angle >= maxSafe && !_repUnsafe) {
      _repUnsafe = true;
      _status = false;
      _safetyFlashUntil = DateTime.now().add(const Duration(seconds: 4));
      final int lim = maxSafe.round();
      _say(trG('Stop! Do not exceed your safe limit of $lim°', 'توقف! لا تتجاوز الحد الآمن $lim درجة'));
    }

    // ---- proactive pain check-in: stalling for > 8 s inside a rep after rep 3 ----
    if (!_baselineMode &&
        _repStartAt != null &&
        !_painAskedThisRep &&
        _reps >= 3 &&
        DateTime.now().difference(_repStartAt!).inMilliseconds > 8000) {
      _painAskedThisRep = true;
      _askPainCheckIn();
    }

    // ---- isometric hold: must stay inside target ± tolerance for the prescribed time (0 = no hold) ----
    final bool inZone = (_angle - ex.target).abs() <= ex.tolerance;
    if (inZone) {
      if (holdMsReq == 0) {
        _repHeld = true; // no isometric hold prescribed
      } else {
        _holdStart ??= DateTime.now();
        if (!_repHeld && DateTime.now().difference(_holdStart!).inMilliseconds >= holdMsReq) {
          _repHeld = true;
          _speak(tx('Hold complete. Now return slowly.'), interrupt: false);
        }
      }
    } else {
      _holdStart = null; // left the zone: the countdown restarts when the patient re-enters it
      _holdCountSpoken = 0;
    }

    if (!_baselineMode) {
      // ---- real-time cues while the rep is in progress ----
      if (_angle > ex.target + ex.tolerance && !_warnedOver) {
        _warnedOver = true;
        _status = false;
        _correction = ex.overCueL;
        _say(ex.overCueL);
      } else if (inZone && !_goodCued && !_warnedOver) {
        _goodCued = true;
        _status = _repUnsafe ? false : true;
        _correction = null;
        // The detailed goodCueL is shown now and spoken when the rep completes (see below).
        _say(ex.goodCueL, speak: false);
        if (holdMsReq > 0) {
          _speak(trG('Hold... One...', 'ثبّت... واحد...'));
          _holdCountSpoken = 1; // "One..." is already part of the cue above
        }
      } else if (!_warnedUnder &&
          !_goodCued &&
          _repPeakFrac >= minPeakFrac &&
          _repPeakAngle < ex.target - ex.tolerance &&
          _repPeakAngle - _angle > 4) {
        // Moving back toward rest without ever reaching the target zone.
        _warnedUnder = true;
        _status = false;
        _correction = ex.underCueL;
        _say(ex.underCueL);
      }

      // ---- spoken hold countdown "One... Two... ... N" while inside target ± tolerance ----
      if (holdMsReq > 0 && _holdStart != null && !_repHeld && inZone) {
        final int heldMs = DateTime.now().difference(_holdStart!).inMilliseconds;
        final int want = clampI(heldMs ~/ 1000 + 1, 1, _holdSecs);
        if (_holdCountSpoken < want) {
          _holdCountSpoken = want;
          _speak('${trG(_countEn[want - 1], _countAr[want - 1])}...', interrupt: false);
        }
      }

      // ---- mid-rep encouragement: 50-80 % of the range, stalled > 1.5 s, target zone not reached yet ----
      if (!inZone && frac >= 0.5 && frac < 0.8 && frac >= _repPeakFrac - 0.05) {
        final DateTime t = DateTime.now();
        if (_stallAnchorAt == null || (_angle - _stallAnchorAngle).abs() > 3) {
          _stallAnchorAngle = _angle; // still moving: restart the stall timer
          _stallAnchorAt = t;
        } else if (t.difference(_stallAnchorAt!).inMilliseconds > 1500 && t.difference(_lastStallCueAt).inSeconds >= 8) {
          _lastStallCueAt = t; // cooldown so the cue never spams
          _stallAnchorAt = t;
          _say(tx('Go a little further'));
        }
      } else {
        _stallAnchorAt = null;
      }
    }

    // ---- rep completes when the joint returns to the rest position ----
    if (frac <= returnFrac) {
      _repActive = false;
      final int repMs = _repStartAt == null ? 1 << 30 : DateTime.now().difference(_repStartAt!).inMilliseconds;
      final bool held = _repHeld;
      final bool unsafe = _repUnsafe;
      _holdStart = null;
      _repHeld = false;
      _repUnsafe = false;
      _repStartAt = null;
      if (_repPeakFrac < minPeakFrac) {
        _say(tx('That movement was too small to count — move through at least half the range.'));
        return;
      }
      final bool reachedZone = (_repPeakAngle - ex.target).abs() <= ex.tolerance;
      final bool tooFast = repMs < minRepMs;
      // Optimal = right range + held for the prescribed time + controlled tempo (>= 1.5 s) + below the safe limit.
      final bool good = reachedZone && held && !tooFast && !unsafe;
      _reps += 1;
      if (good) {
        _goodReps += 1;
      }
      _peaks.add(_repPeakAngle);
      _lastPeak = _repPeakAngle;
      _status = good;
      if (_baselineMode) {
        _status = true;
        if (_reps >= _targetReps) {
          _finishBaseline();
        } else {
          _speak(txf('Rep {0}', <Object?>[_reps]), interrupt: false);
        }
        return;
      }
      if (unsafe) {
        _status = false;
        _correction = trG('Rep marked unsafe — stay below your safe limit.', 'تم تعليم هذا التكرار كغير آمن — ابقَ أقل من الحد الآمن.');
      } else if (tooFast) {
        _status = false;
        _correction = tx('Slow down — control the movement.');
        _say(tx('Slow down — control the movement.'));
      } else if (reachedZone && !held) {
        _status = false;
        _correction = _holdPhrase(optimal: false);
        _say(_holdPhrase(optimal: true));
      } else if (good) {
        // Detailed encouragement now, after the hold, so it never delays the countdown.
        _say(ex.goodCueL);
      } else if (!_goodCued && !_warnedOver && !_warnedUnder) {
        if (_repPeakAngle < ex.target) {
          _correction = ex.underCueL;
          _say(ex.underCueL);
        } else {
          _correction = ex.overCueL;
          _say(ex.overCueL);
        }
      }
      if (_reps >= _targetReps) {
        _finishSet();
      } else {
        // Spoken rep count, queued after any correction that is still playing.
        _speak(txf('Rep {0}', <Object?>[_reps]), interrupt: false);
      }
    }
  }

  // ------------------------------------------------ pain angle + healthy side baseline
  /// Records the exact current joint angle as a pain angle for this set (button or voice "pain" / "ألم").
  void _markPainAngle() {
    if (!_running || _connecting || !_hasReading || _baselineMode) return;
    final DateTime now = DateTime.now();
    if (now.difference(_lastPainMarkAt).inMilliseconds < 1500) return; // never double-record one utterance
    _lastPainMarkAt = now;
    final int a = _angle.round();
    setState(() {
      _painAngles.add(a.toDouble());
      if (_painAngles.length > 50) _painAngles.removeAt(0);
      _say(trG('Pain angle $a° recorded', 'تم تسجيل زاوية الألم $a درجة'));
    });
  }

  void _startBaseline() {
    if (_running || _connecting || _saving) return;
    _resetSet(silent: true);
    setState(() {
      _baselineMode = true;
      _say(trG('Healthy-side baseline: do 3 slow reps with your HEALTHY side, as far as is comfortable.',
          'خط أساس الجانب السليم: قم بـ 3 تكرارات بطيئة بالجانب السليم إلى أقصى مدى مريح.'));
    });
    _start();
  }

  /// Saves the average peak of the 3 healthy-side reps as users/{uid}.healthyBaselines.{exerciseId}.
  Future<void> _finishBaseline() async {
    final ExerciseDef ex = _ex;
    final double avg = _peaks.isEmpty ? 0 : _peaks.fold<double>(0, (double a, double b) => a + b) / _peaks.length;
    _startToken++;
    _poseTimer?.cancel();
    stopMediaPipeSafe();
    _running = false;
    _connecting = false;
    _repActive = false;
    _angle = ex.rest;
    _baselineMode = false;
    _reps = 0;
    _goodReps = 0;
    _peaks.clear();
    _lastPeak = null;
    _painAngles.clear();
    if (avg <= 0) return;
    final String uid = ProfileScope.read(context).uid;
    try {
      await Repo.saveHealthyBaseline(uid, ex.id, avg);
      if (!mounted) return;
      final int v = avg.round();
      setState(() => _say(trG('Healthy-side baseline saved: $v°. Your symmetry (LSI) will now appear with each session.',
          'تم حفظ خط أساس الجانب السليم: $v درجة. سيظهر مؤشر التماثل (LSI) مع كل جلسة.')));
      showTbSnack(context, trG('Healthy-side baseline saved: $v°', 'تم حفظ خط أساس الجانب السليم: $v درجة'),
          color: kGreen, icon: Icons.balance);
    } catch (e) {
      if (mounted) {
        showTbSnack(context, txf('Could not save your session: {0}', <Object?>[friendlyError(e, where: 'baseline')]),
            color: kRed, icon: Icons.cloud_off);
      }
    }
  }

  void _finishSet() {
    _startToken++;
    _poseTimer?.cancel();
    stopMediaPipeSafe();
    _running = false;
    _connecting = false;
    _repActive = false;
    _angle = _ex.rest;
    String first = 'there';
    try {
      first = ProfileScope.read(context).firstName;
    } catch (_) {}
    final double avgPeak = _peaks.isEmpty ? 0 : _peaks.fold<double>(0, (double a, double b) => a + b) / _peaks.length;
    final double diff = avgPeak - _ex.target;
    final String closeness = diff.abs() <= _ex.tolerance
        ? txf('right on your {0}° target', <Object?>[_ex.target.round()])
        : (diff < 0
            ? txf('{0}° short of your {1}° target', <Object?>[diff.abs().round(), _ex.target.round()])
            : txf('{0}° past your {1}° target', <Object?>[diff.round(), _ex.target.round()]));
    final String advice = _goodReps >= 8
        ? tx('Excellent work.')
        : (_goodReps >= 5
            ? tx('Solid effort — aim for steadier two-second holds next set.')
            : tx('Keep going — slow, controlled reps with a two-second hold will build your range.'));
    final RehabRx? rx = _plan;
    _setsDone += 1;
    String setsNote = '';
    if (rx?.sets != null) {
      final int total = rx!.sets!;
      setsNote = _setsDone >= total
          ? ' ${trG('All $total prescribed sets are done — save your session.', 'أنهيت كل المجموعات الموصوفة ($total) — احفظ جلستك.')}'
          : ' ${trG('Set $_setsDone of $total done.', 'تمت المجموعة $_setsDone من $total.')}';
    }
    if (rx?.restSeconds != null) _restTotal = rx!.restSeconds!;
    _say('${txf('Set complete, {0}! {1} of {2} reps were good. ' 'Your average peak angle was {3}°, {4}. {5} ' 'Rest timer started — rate your pain below, then save your session.', <Object?>[first, _goodReps, _targetReps, avgPeak.round(), closeness, advice])}$setsNote');
    _restLeft = _restTotal;
    _startRestInternal();
  }

  void _selectExercise(int index) {
    if (index == _exIndex) return;
    _queuedEasier = null;
    _startToken++;
    _poseTimer?.cancel();
    if (_running) {
      stopMediaPipeSafe();
    }
    setState(() {
      _exIndex = index;
      _running = false;
      _connecting = false;
      _angle = _rx(kExercises[index]).rest;
      _reps = 0;
      _goodReps = 0;
      _peaks.clear();
      _lastPeak = null;
      _painAngles.clear();
      _baselineMode = false;
      _setsDone = 0;
      _resetTracking();
      final ExerciseDef ex = _rx(kExercises[index]);
      _say(txf('{0} selected. Target {1}°. {2}', <Object?>[ex.nameL, ex.target.round(), ex.setupCueL]));
    });
    _publishActiveKind();
  }

  // ------------------------------------------- gestures, voice & pain-adaptive safety
  bool get _painAdaptActive {
    final int p = _pain.round();
    return (p == 6 || p == 7) && !_painAdaptDismissed;
  }

  /// Next-gentler exercise for the same joint (smaller range of motion), or null if already the gentlest.
  int? _easierIndex() {
    final ExerciseDef cur = _ex;
    double demand(ExerciseDef e) => (e.target - e.rest).abs();
    int? best;
    for (int i = 0; i < kExercises.length; i++) {
      final ExerciseDef e = _rx(kExercises[i]);
      if (e.kind != cur.kind || demand(e) >= demand(cur)) continue;
      if (best == null || demand(e) > demand(_rx(kExercises[best]))) best = i;
    }
    return best;
  }

  void _applyPainAdapt() {
    if (!_painAdaptActive) return;
    final int? idx = _easierIndex();
    setState(() => _painAdaptDismissed = true);
    if (idx == null) {
      setState(() {
        _say(tx('You are already on the gentlest option for this joint. Rest now, and tell your therapist if the pain continues.'));
        _restLeft = _restTotal;
        _startRestInternal();
      });
      return;
    }
    final ExerciseDef easier = _rx(kExercises[idx]);
    if (_reps == 0 && !_running) {
      _selectExercise(idx);
      if (mounted) {
        setState(() => _say(txf('Okay, I switched you to {0}, a gentler option with a {1}° target.', <Object?>[easier.nameL, easier.target.round()])));
      }
    } else {
      setState(() {
        _queuedEasier = idx;
        _say(txf('Okay. After you save this session I will switch you to {0}, a gentler option.', <Object?>[easier.nameL]));
      });
    }
  }

  void _nextExercise() {
    if (_running || _reps > 0) return; // never throw away a set in progress
    final List<int> visible = <int>[
      for (int i = 0; i < kExercises.length; i++)
        if (_jointFilter == 'All' || _rx(kExercises[i]).joint == _jointFilter) i,
    ];
    if (visible.isEmpty) return;
    final int pos = visible.indexOf(_exIndex);
    _selectExercise(visible[(pos + 1) % visible.length]);
  }

  /// Runs every 300 ms: head-nod / hand gestures from MediaPipe and voice "yes" for the pain banner.
  void _assistPoll() {
    if (!mounted) return;
    final String g = takeJsGesture();
    if (g == 'head_nod_yes') {
      if (_painAdaptActive) _applyPainAdapt();
    } else if (g == 'toggle_start_pause') {
      if (!_saving && !_connecting) {
        if (_running) {
          _pause();
        } else {
          _start();
        }
      }
    } else if (g == 'next_exercise') {
      _nextExercise();
    }

    // Never listen while another tab is showing (the coach tab stays mounted inside the IndexedStack).
    // Hands-free Voice Coach: while the coach session is on (or a pain check / pain-adapt prompt is open)
    // the continuous recogniser stays open. Speech recognition is always English (en-US).
    final bool wantListen = widget.isActive && (_talking || _painAdaptActive || _painCheckActive) && speechAvailable;
    if (wantListen) {
      _assistTicks++;
      if (!_adaptListening) {
        _adaptListening = true;
        _adaptArabic = kArabic;
        _assistTicks = 0;
        startSpeechSafe('en-US');
      } else if (_adaptArabic != kArabic) {
        // The UI language was switched while listening: re-sync the recogniser (still English).
        _adaptArabic = kArabic;
        startSpeechSafe('en-US');
      } else if (_assistTicks % 8 == 0 && !jsIsListening()) {
        // One-shot recognisers stop after a phrase: keep the microphone open.
        startSpeechSafe('en-US');
      }
      final String act = speechActivity();
      final String interim = speechInterim();
      if (mounted && (act != _voiceActivity || interim != _voiceInterim)) {
        setState(() {
          _voiceActivity = act;
          _voiceInterim = interim;
        });
      }
      final String errCode = takeSpeechError();
      if (errCode.isNotEmpty) {
        final String msg = speechErrorMessage(errCode);
        if (msg.isNotEmpty && errCode != _lastVoiceErr && mounted) {
          showTbSnack(context, msg, color: kRed, icon: Icons.mic_off);
        }
        _lastVoiceErr = errCode;
        if ((errCode == 'permission_denied' || errCode == 'no_microphone' || errCode == 'microphone_error' || errCode == 'unsupported') && mounted) {
          setState(() => _talking = false);
          _adaptListening = false;
          stopSpeechSafe();
          return;
        }
      }
      final String t = takeSpeechTranscript();
      if (t.isNotEmpty) {
        _lastVoiceErr = '';
        _onSpeech(t);
      }
    } else if (_adaptListening) {
      _adaptListening = false;
      stopSpeechSafe();
    }
  }

  // ---------------------------------------------- two-way voice coach
  bool get _painCheckActive => _painCheckUntil != null && DateTime.now().isBefore(_painCheckUntil!);

  void _clearSpeechBuffer() {
    _speechDebounce?.cancel();
    _speechRearms = 0;
    if (_speechBuffer.isNotEmpty && mounted) {
      setState(() => _speechBuffer = '');
    } else {
      _speechBuffer = '';
    }
  }

  /// True when [t] is a short control / safety phrase that must run immediately
  /// (start / pause / reset / pain 1-10 / yes), never wait in the speech buffer.
  bool _isImmediateCommand(String t) {
    final String q = t.toLowerCase().trim();
    final int words = q.split(RegExp(r'\s+')).length;
    if (_extractPain(t) != null) return true;
    if (_painCheckActive &&
        _hasAny(q, <String>['no', 'none', 'nope', 'nothing', 'fine', 'good'], <String>['لا', 'مفيش', 'مافيش', 'كويس', 'تمام'])) {
      return true;
    }
    if (_painAdaptActive && isYesPhrase(t)) return true;
    if (_talking && words <= 8) {
      if (_hasAny(q, <String>['reset', 'restart'], <String>['عيد', 'إعادة', 'اعادة', 'ريست'])) return true;
      if (_hasAny(q, <String>['pause', 'stop', 'wait'], <String>['وقف', 'توقف', 'وقّف', 'استراحة'])) return true;
      if (_hasAny(q, <String>['start', 'begin', 'resume', 'go'], <String>['ابدأ', 'ابدا', 'ابدء', 'يلا'])) return true;
    }
    return false;
  }

  /// Appends a recognised chunk to the buffer and (re)starts the 0.75 s silence timer.
  /// Only after 0.75 s without new speech is the COMPLETE sentence sent to the coach.
  void _bufferSpeech(String chunk) {
    final String clean = sanitizeInput(chunk, maxLen: kMaxChatLen);
    if (clean.isEmpty) return;
    setState(() {
      _speechBuffer = _speechBuffer.isEmpty ? clean : '$_speechBuffer $clean';
      if (_speechBuffer.length > kMaxChatLen) _speechBuffer = _speechBuffer.substring(0, kMaxChatLen);
    });
    _speechRearms = 0;
    _armSpeechDebounce();
  }

  void _armSpeechDebounce([int ms = 750]) {
    _speechDebounce?.cancel();
    _speechDebounce = Timer(Duration(milliseconds: ms), () {
      if (!mounted) return;
      // Still talking / a chunk is being transcribed: wait a little longer (bounded).
      if (_speechRearms < 6 && speechActivity().isNotEmpty) {
        _speechRearms++;
        _armSpeechDebounce(600);
        return;
      }
      final String full = _speechBuffer.trim();
      _speechRearms = 0;
      setState(() => _speechBuffer = '');
      if (full.isNotEmpty) _askCoach(full);
    });
  }

  /// Hands-free Voice Coach: ONE tap turns the continuous English conversation on, the next tap turns it off.
  /// While it is on, the Whisper VAD engine hears each finished sentence and _assistPoll hands it to
  /// _onSpeech -> _askCoach with no further taps; the mic is paused while the coach speaks and resumes afterwards.
  void _toggleTalk() {
    unlockAudioPlayback(); // user gesture: pre-unlock audio playback for the TTS fallback
    if (!speechAvailable) {
      showTbSnack(context, tx('Speech recognition is not available in this browser — use Chrome or Edge.'),
          color: kRed, icon: Icons.mic_off);
      return;
    }
    if (!_talking) {
      // Turn ON: silence the coach, clear any half-heard sentence and start continuous English listening.
      _stopSpeaking();
      _clearSpeechBuffer();
      _micLang = 'en';
      setState(() {
        _talking = true;
        _heard = '';
        _lastVoiceErr = '';
        _voiceActivity = '';
        _voiceInterim = '';
      });
      _adaptListening = true;
      _adaptArabic = kArabic;
      _assistTicks = 0;
      startSpeechSafe('en-US');
    } else {
      // Turn OFF: release the microphone and silence the coach.
      setState(() {
        _talking = false;
        _voiceActivity = '';
        _voiceInterim = '';
      });
      _adaptListening = false;
      stopSpeechSafe();
      _stopSpeaking();
      _clearSpeechBuffer();
    }
  }

  bool _looksLikeEcho(String t) {
    Set<String> toks(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((String w) => w.length > 1)
        .toSet();
    final Set<String> heard = toks(t);
    if (heard.length < 3) return false;
    final Set<String> said = toks(_coachMsg);
    final int hit = heard.where(said.contains).length;
    return hit / heard.length >= 0.7;
  }

  bool _hasAny(String q, List<String> en, List<String> ar) {
    for (final String w in en) {
      if (RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(q)) return true;
    }
    for (final String w in ar) {
      if (q.contains(w)) return true;
    }
    return false;
  }

  /// Pain rating 1–10 from speech: "pain 7", "الألم 7"; any bare number while a check-in is open.
  int? _extractPain(String raw) {
    String s = raw.toLowerCase();
    const String arDigits = '٠١٢٣٤٥٦٧٨٩';
    for (int i = 0; i < 10; i++) {
      s = s.replaceAll(arDigits[i], '$i');
    }
    final bool cue = RegExp(r'(pain|hurts?|rating|الألم|الالم|ألم|الم|وجع)').hasMatch(s);
    if (!cue && !_painCheckActive) return null;
    final RegExpMatch? m = RegExp(r'\b(10|[1-9])\b').firstMatch(s);
    if (m != null) return int.parse(m.group(1)!);
    const Map<String, int> en = <String, int>{
      'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
    };
    for (final MapEntry<String, int> e in en.entries) {
      if (RegExp('\\b${e.key}\\b').hasMatch(s)) return e.value;
    }
    const Map<String, int> ar = <String, int>{
      'عشرة': 10, 'تسعة': 9, 'تمانية': 8, 'ثمانية': 8, 'سبعة': 7, 'ستة': 6, 'خمسة': 5, 'اربعة': 4, 'أربعة': 4,
      'تلاتة': 3, 'ثلاثة': 3, 'اتنين': 2, 'اثنين': 2, 'إثنين': 2, 'واحد': 1,
    };
    for (final MapEntry<String, int> e in ar.entries) {
      if (s.contains(e.key)) return e.value;
    }
    return null;
  }

  void _setPainByVoice(int rating) {
    setState(() {
      _pain = rating.toDouble();
      if (rating != 6 && rating != 7) _painAdaptDismissed = false;
      _painCheckUntil = null;
    });
    if (rating >= 8) {
      if (_running) _pause();
      setState(() => _say(trG(
          'Pain $rating out of 10 is high. Stop now and rest — I paused your set. Save the session so your therapist is alerted.',
          'الألم $rating من 10 مرتفع. توقف الآن واسترح — لقد أوقفت التمرين مؤقتاً. احفظ الجلسة ليصل تنبيه إلى معالجك.')));
    } else if (rating >= 6) {
      setState(() => _say(trG(
          'Noted, pain $rating out of 10. I can switch you to an easier exercise — say yes to confirm.',
          'تم تسجيل الألم $rating من 10. يمكنني نقلك لتمرين أسهل — قل نعم للتأكيد.')));
    } else {
      setState(() => _say(trG(
          'Thanks, pain $rating out of 10 noted. Keep going, slowly and carefully.',
          'شكراً، سجلت الألم $rating من 10. أكمل ببطء وحذر.')));
    }
  }

  void _askPainCheckIn() {
    _painCheckUntil = DateTime.now().add(const Duration(seconds: 25));
    _say(trG('You are taking a while on this rep. Are you feeling any pain? Tell me your pain from 1 to 10.',
        'لاحظت أنك تأخرت في هذا التكرار. هل تشعر بألم؟ قل لي درجة ألمك من 1 إلى 10.'));
  }

  void _onSpeech(String t) {
    if (_looksLikeEcho(t)) return;
    final String q = t.toLowerCase().trim();
    final int words = q.split(RegExp(r'\s+')).length;
    // Never act on the same sentence twice within 4 seconds.
    final String norm = q.replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), ' ').trim();
    final DateTime nowT = DateTime.now();
    if (norm.isNotEmpty && norm == _lastHeardNorm && nowT.difference(_lastHeardAt).inMilliseconds < 4000) return;
    _lastHeardNorm = norm;
    _lastHeardAt = nowT;
    setState(() => _heard = t);

    // Short control / safety commands cancel any pending sentence and run immediately.
    if (_isImmediateCommand(t)) _clearSpeechBuffer();

    // "pain" / "hurts" / "ألم" / "وجع" during an active set: record the current angle (painful arc).
    if (_running && _hasAny(q, <String>['pain', 'hurts', 'hurt'], <String>['ألم', 'الم', 'وجع'])) {
      _markPainAngle();
      if (_extractPain(t) == null && words <= 6) return;
    }

    final int? rating = _extractPain(t);
    if (rating != null) {
      _setPainByVoice(rating);
      return;
    }
    if (_painCheckActive && _hasAny(q, <String>['no', 'none', 'nope', 'nothing', 'fine', 'good'],
        <String>['لا', 'مفيش', 'مافيش', 'كويس', 'تمام'])) {
      setState(() {
        _painCheckUntil = null;
        _say(trG('Great, no pain. Keep going!', 'ممتاز، لا ألم. أكمل!'));
      });
      return;
    }
    if (_painAdaptActive && isYesPhrase(t)) {
      _applyPainAdapt();
      return;
    }
    if (!_talking) return;

    if (words <= 8) {
      if (_hasAny(q, <String>['reset', 'restart'], <String>['عيد', 'إعادة', 'اعادة', 'ريست'])) {
        _resetSet();
        return;
      }
      if (_hasAny(q, <String>['pause', 'stop', 'wait'], <String>['وقف', 'توقف', 'وقّف', 'استراحة'])) {
        if (_running) _pause();
        return;
      }
      if (_hasAny(q, <String>['start', 'begin', 'resume', 'go'], <String>['ابدأ', 'ابدا', 'ابدء', 'يلا'])) {
        if (!_running && !_connecting && !_saving) _start();
        return;
      }
    }
    if (speechEngine() == 'whisper') {
      // The Whisper VAD engine already returns complete utterances: no extra buffering delay.
      _askCoach(t);
      return;
    }
    _bufferSpeech(t);
  }

  String _shortOffline(String question) {
    final String flat = rehabBotReply(question).replaceAll('\n', ' ').replaceAll('•', ' ').replaceAll(RegExp(r'\s+'), ' ');
    if (flat.length <= 230) return flat;
    final String cut = flat.substring(0, 230);
    final int dot = cut.lastIndexOf('.');
    return dot > 60 ? cut.substring(0, dot + 1) : cut;
  }

  /// Sends a spoken question to the AI together with the live workout context and speaks the answer.
  Future<void> _askCoach(String rawQuestion) async {
    final String question = sanitizeInput(rawQuestion, maxLen: kMaxChatLen);
    if (question.isEmpty) return;
    if (_asking) {
      // Keep the latest sentence instead of dropping it while an answer is in flight.
      _pendingQuestion = question;
      return;
    }
    // Client-side rate limit: at least 2.5 s between AI calls (safety replies are never delayed).
    if (emergencyReply(question) == null) {
      final Duration since = DateTime.now().difference(_lastAiCallAt);
      if (since < kAiCooldown) {
        _pendingQuestion = question;
        _aiCooldownTimer?.cancel();
        _aiCooldownTimer = Timer(kAiCooldown - since, () {
          final String? next = _pendingQuestion;
          _pendingQuestion = null;
          if (next != null && mounted) _askCoach(next);
        });
        return;
      }
      _lastAiCallAt = DateTime.now();
    }
    _asking = true;
    String? spokenOverride;
    try {
      final ExerciseDef ex = _ex;
      final String form = _status == null
          ? tx('no verdict yet')
          : (_status! ? tx('optimal posture') : txf('needs adjustment{0}', <Object?>[_correction != null ? ' ($_correction)' : '']));
      final String live = 'Exercise: ${ex.name} (${ex.joint}); live joint angle: ${_angle.round()} deg; '
          'target angle: ${ex.target.round()} deg (+/-${ex.tolerance.round()}); reps completed: $_reps of $_targetReps '
          '(optimal $_goodReps); camera running: $_running; form status: $form; pain slider: ${_pain.round()}/10.';
      final bool rehabQ = looksRehabRelated(question) ||
          (_coachHistory.isNotEmpty && question.trim().split(RegExp(r'\s+')).length <= 6);
      final String system = "You are TherapyBuddy's voice assistant. You can talk about ANY topic (science, technology, school, "
          'everyday questions, general knowledge) and you are also the live rehab voice coach for a patient who may be exercising right now. '
          'Always reply in concise, plain-spoken English. '
          'Use at most 3 short sentences (no markdown, no lists, no emojis) because your answer is read aloud. '
          'Use earlier turns of this conversation to understand follow-up questions. '
          'Never give medication advice or diagnoses and never change a prescribed plan; if the person reports severe or unusual symptoms, '
          'tell them to stop and contact their therapist. You cannot create images or videos.'
          '${rehabQ ? '\nLive workout data (use only if relevant): $live' : ''}';
      String reply;
      if (emergencyReply(question) != null) {
        if (_running) _pause();
        reply = 'Please stop exercising now. If you have chest pain or trouble breathing call emergency services, otherwise contact your therapist today.';
      } else if (!geminiConfigured) {
        reply = _shortOffline(question);
      } else {
        try {
          reply = cleanAi(await geminiGenerate(
            systemInstruction: system,
            contents: <Map<String, dynamic>>[
              ..._coachHistory,
              <String, dynamic>{
                'role': 'user',
                'parts': <Map<String, dynamic>>[
                  <String, dynamic>{'text': question},
                ],
              },
            ],
            timeout: const Duration(seconds: 25),
          ));
          _coachHistory
            ..add(<String, dynamic>{
              'role': 'user',
              'parts': <Map<String, dynamic>>[
                <String, dynamic>{'text': question},
              ],
            })
            ..add(<String, dynamic>{
              'role': 'model',
              'parts': <Map<String, dynamic>>[
                <String, dynamic>{'text': reply},
              ],
            });
          while (_coachHistory.length > 8) {
            _coachHistory.removeRange(0, 2);
          }
        } catch (e) {
          // Show the exact error (same as the chat tab); speak only a short generic line.
          final String why = friendlyError(e, where: 'coach AI');
          reply = '⚠️ AI request failed: $why';
          spokenOverride = 'Sorry, I could not reach the AI coach right now. Please try again in a moment.';
        }
      }
      if (!mounted) return;
      if (spokenOverride != null) {
        setState(() => _say(reply, speak: false));
        _speak(spokenOverride);
      } else {
        setState(() => _say(reply));
      }
    } finally {
      _asking = false;
      final String? next = _pendingQuestion;
      _pendingQuestion = null;
      if (next != null && mounted) {
        _askCoach(next);
      }
    }
  }

  // -------------------------------------------------------------- rest timer
  void _startRestInternal() {
    _restTimer?.cancel();
    if (_restLeft <= 0) {
      _restLeft = _restTotal;
    }
    _restRunning = true;
    _restTimer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        _restLeft -= 1;
        if (_restLeft <= 0) {
          _restLeft = 0;
          _restRunning = false;
          t.cancel();
          _say(tx('Rest complete — you are ready for your next set!'));
        }
      });
    });
  }

  void _pauseRest() {
    _restTimer?.cancel();
    setState(() => _restRunning = false);
  }

  void _resetRest() {
    _restTimer?.cancel();
    setState(() {
      _restRunning = false;
      _restLeft = _restTotal;
    });
  }

  void _setRestTotal(int seconds) {
    _restTimer?.cancel();
    setState(() {
      _restTotal = seconds;
      _restLeft = seconds;
      _restRunning = false;
    });
  }

  /// Tells the patient how (and why) the Adaptive Plan Engine changed the next session's plan.
  /// Shown right after the "session saved" snackbar so neither message hides the other.
  /// [delayMs] is 0 right after a badge dialog was dismissed (the person is already looking at the screen) and
  /// ~4.3 s otherwise so the "session saved" snackbar is not replaced instantly. The summary is also spoken.
  void _announceAdjustment(PlanAdjustment adj, {int delayMs = 4300}) {
    final String msg = '${trG('Next session plan adjusted', 'تم تعديل خطة جلستك القادمة')}: ${adj.describe()}';
    Future<void>.delayed(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      showTbSnack(
        context,
        msg,
        color: adj.isEasier ? kAmberText : kGreen,
        icon: adj.isEasier ? Icons.trending_down : Icons.trending_up,
        duration: const Duration(seconds: 9),
      );
      _speak(msg); // no-op when the voice coach is switched off
    });
  }

  // -------------------------------------------------------------- pain & save
  Future<void> _saveSession() async {
    if (_saving) return;
    final UserProfile me = ProfileScope.read(context);
    if (_reps == 0) {
      showTbSnack(context, tx('Complete at least one rep with the AI Camera Coach (press Start Set) before saving.'),
          icon: Icons.info_outline);
      return;
    }
    if (_baselineMode) {
      showTbSnack(context, trG('Finish or reset the healthy-side baseline first.', 'أنهِ أو أعد ضبط خط أساس الجانب السليم أولاً.'),
          icon: Icons.info_outline);
      return;
    }
    final ExerciseDef ex = _ex;
    final int pain = _pain.round();

    final double avgPeak = _peaks.fold<double>(0, (double a, double b) => a + b) / _peaks.length;
    final double rom = clampD((avgPeak - ex.rest) / (ex.target - ex.rest) * 100, 0, 125);
    final SessionLog log = SessionLog(
      patientId: me.uid,
      patientName: me.name,
      exerciseId: ex.id,
      exerciseName: ex.name,
      joint: ex.joint,
      reps: _reps,
      goodReps: _goodReps,
      peakAngle: avgPeak,
      target: ex.target,
      romPercent: rom,
      pain: pain,
      symptoms: _symptoms.isEmpty ? <String>['None reported'] : _symptoms.toList(),
      time: DateTime.now(),
      difficulty: _difficulty,
      painAngles: List<double>.from(_painAngles),
    );

    setState(() => _saving = true);
    try {
      final SaveSessionResult saved = await Repo.saveSession(me, log);
      final List<BadgeDef> newly = saved.badges;
      final PlanAdjustment? adjustment = saved.adjustment;
      if (!mounted) return;

      _resetSet(silent: true);
      setState(() {
        _setsDone = 0;
        _symptoms.clear();
        _pain = 3;
        _difficulty = kDiffJustRight;
        _say(txf('Session saved. Your streak is now {0} days — fantastic consistency!', <Object?>[Repo.nextStreakFor(me)]));
      });
      final int? queued = _queuedEasier;
      _queuedEasier = null;
      if (queued != null && queued != _exIndex) {
        _selectExercise(queued);
        if (mounted) {
          showTbSnack(context, txf('Switched to a gentler exercise: {0}.', <Object?>[_rx(kExercises[queued]).nameL]),
              color: kAmberText, icon: Icons.trending_down);
        }
      }

      if (pain >= 8) {
        showTbSnack(context, txf('Session saved with a RED FLAG — your therapist has been alerted ({0}/10 pain).', <Object?>[pain]),
            color: kRed, icon: Icons.warning_amber_rounded);
      } else {
        showTbSnack(context, txf('Session saved! 🔥 Streak: {0} days', <Object?>[Repo.nextStreakFor(me)]), color: kGreen);
      }
      // Badge dialog first; the plan-adjustment notice comes AFTER it closes so it is never hidden behind it.
      if (newly.isNotEmpty) {
        await showBadgeDialog(context, newly);
      }
      if (adjustment != null && mounted) {
        _announceAdjustment(adjustment, delayMs: newly.isEmpty ? 4300 : 300);
      }
    } catch (e) {
      if (mounted) {
        showTbSnack(context, txf('Could not save your session: {0}', <Object?>[friendlyError(e, where: 'saveSession')]), color: kRed, icon: Icons.cloud_off);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final UserProfile me = ProfileScope.of(context);
    final bool wide = MediaQuery.sizeOf(context).width >= 1100;
    final Widget libraryPanel = _buildLibrary(context);
    final Widget camera = _buildCamera(context);
    final Widget coach = _buildCoach(context);
    final Widget pain = _buildPain(context, me);

    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (me.therapistNote.isNotEmpty || me.rehabPlan.isNotEmpty) ...<Widget>[
            _buildTherapistBanner(context, me),
            kGap,
          ],
          _buildBanner(context, me),
          kGap,
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 7, child: Column(children: <Widget>[camera, kGap, coach])),
                const SizedBox(width: 20),
                Expanded(flex: 5, child: Column(children: <Widget>[libraryPanel, kGap, pain])),
              ],
            )
          else ...<Widget>[libraryPanel, kGap, camera, kGap, coach, kGap, pain],
        ],
      ),
    );
  }


  // ------------------------------------------------ therapist prescription banner
  Widget _buildTherapistBanner(BuildContext context, UserProfile me) {
    final List<String> lines = <String>[];
    for (final ExerciseDef e in kExercises) {
      final RehabRx? rx = me.rehabPlan[e.id];
      if (rx == null) continue;
      final double t = rx.target ?? e.target;
      lines.add('${e.nameL}: ${t.round()}° × ${rx.reps ?? 10} ${trG('reps', 'تكرار')}');
    }
    final String by = me.therapistNoteBy.isEmpty ? '' : me.therapistNoteBy;
    final DateTime? at = me.therapistNoteAt;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF4C1D95), Color(0xFF7C3AED)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFFFE082), width: 2),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x557C3AED), blurRadius: 22, offset: Offset(0, 8)),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.assignment_ind, color: Colors.white, size: tbIcon(context, 26)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(tx('Prescribed by Therapist'),
                    style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1)),
                if (me.therapistNote.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(me.therapistNote,
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, height: 1.35)),
                  if (by.isNotEmpty || at != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('— ${by.isEmpty ? trG('Your therapist', 'معالجك') : by}${at == null ? '' : ' · ${fmtDateTime(at)}'}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                    ),
                ],
                if (lines.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final String l in lines)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0x26FFFFFF),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0x55FFFFFF)),
                          ),
                          child: Text(l, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------- reminders + rest timer
  Widget _buildBanner(BuildContext context, UserProfile me) {
    final DateTime now = DateTime.now();
    int? nextIdx;
    for (int i = 0; i < kReminders.length; i++) {
      if (_mutedReminders.contains(i)) continue;
      final ReminderSlot r = kReminders[i];
      if (DateTime(now.year, now.month, now.day, r.hour, r.minute).isAfter(now)) {
        nextIdx = i;
        break;
      }
    }
    final String greeting = now.hour < 12 ? tx('Good morning') : (now.hour < 17 ? tx('Good afternoon') : tx('Good evening'));

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF0B3D91), Color(0xFF1565C0), Color(0xFF26A0DA)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x330B3D91), blurRadius: 24, offset: Offset(0, 10)),
        ],
      ),
      child: Wrap(
        spacing: 28,
        runSpacing: 20,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('$greeting, ${me.firstName} 👋',
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.notifications_active, color: const Color(0xFFFFE082), size: tbIcon(context, 18)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(txf('Smart Reminders · {0} — three short sessions keep recovery on track.', <Object?>[fmtDay(now)]),
                          style: const TextStyle(color: Colors.white70, fontSize: 14)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    for (int i = 0; i < kReminders.length; i++) _reminderPill(context, i, now, nextIdx),
                  ],
                ),
              ],
            ),
          ),
          _buildRestTimer(context),
        ],
      ),
    );
  }

  Widget _reminderPill(BuildContext context, int i, DateTime now, int? nextIdx) {
    final ReminderSlot r = kReminders[i];
    final DateTime at = DateTime(now.year, now.month, now.day, r.hour, r.minute);
    final bool muted = _mutedReminders.contains(i);
    final bool isNext = i == nextIdx;
    String status;
    Color statusColor;
    if (muted) {
      status = tx('Muted');
      statusColor = Colors.white54;
    } else if (isNext) {
      final Duration diff = at.difference(now);
      status = txf('Next · in {0}h {1}m', <Object?>[diff.inHours, diff.inMinutes % 60]);
      statusColor = const Color(0xFFFFE082);
    } else if (at.isBefore(now)) {
      status = tx('Earlier today');
      statusColor = Colors.white70;
    } else {
      status = tx('Upcoming');
      statusColor = Colors.white70;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: isNext ? const Color(0x33FFFFFF) : const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isNext ? const Color(0xFFFFE082) : const Color(0x33FFFFFF), width: isNext ? 2 : 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '${r.label} · ${tx(r.title)}',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  decoration: muted ? TextDecoration.lineThrough : null,
                  decorationColor: Colors.white70,
                ),
              ),
              Text(status, style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: muted ? tx('Unmute reminder') : tx('Mute reminder'),
            onPressed: () => setState(() {
              if (muted) {
                _mutedReminders.remove(i);
              } else {
                _mutedReminders.add(i);
              }
            }),
            icon: Icon(muted ? Icons.notifications_off : Icons.notifications, size: tbIcon(context, 18)),
          ),
        ],
      ),
    );
  }

  Widget _buildRestTimer(BuildContext context) {
    final double progress = _restTotal == 0 ? 0 : _restLeft / _restTotal;
    final double dial = AppScope.of(context).isSeniorMode ? 118 : 96;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0x26FFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x40FFFFFF)),
      ),
      child: Wrap(
        spacing: 18,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          SizedBox(
            width: dial,
            height: dial,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 8,
                  backgroundColor: const Color(0x33FFFFFF),
                  color: _restRunning ? const Color(0xFFFFE082) : Colors.white,
                ),
                Center(
                  child: Text(
                    '${two(_restLeft ~/ 60)}:${two(_restLeft % 60)}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20),
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.timer, color: Colors.white, size: tbIcon(context, 20)),
                  const SizedBox(width: 6),
                  Text(tx('Rest Timer'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final int sec in restOptions)
                    choicePill(
                      label: txf('{0}s', <Object?>[sec]),
                      selected: _restTotal == sec,
                      onDark: true,
                      onTap: () => _setRestTotal(sec),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: _restRunning ? _pauseRest : () => setState(_startRestInternal),
                    icon: Icon(_restRunning ? Icons.pause : Icons.play_arrow),
                    label: Text(_restRunning ? tx('Pause') : tx('Start Rest')),
                  ),
                  FilledButton.icon(
                    onPressed: _resetRest,
                    icon: const Icon(Icons.replay),
                    label: Text(tx('Reset')),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------- exercise library
  Widget _buildLibrary(BuildContext context) {
    return Panel(
      title: tx('Medical Exercise Library'),
      icon: Icons.menu_book,
      child: _libraryBody(context),
    );
  }

  Widget _libraryBody(BuildContext context) {
    final List<int> visible = <int>[
      for (int i = 0; i < kExercises.length; i++)
        if (_jointFilter == 'All' || _rx(kExercises[i]).joint == _jointFilter) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final String f in kJointFilters)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: choicePill(
                    label: f,
                    selected: _jointFilter == f,
                    onTap: () => setState(() => _jointFilter = f),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (int n = 0; n < visible.length; n++)
          Padding(
            padding: EdgeInsets.only(bottom: n == visible.length - 1 ? 0 : 12),
            child: _exerciseTile(context, visible[n]),
          ),
      ],
    );
  }

  Widget _exerciseTile(BuildContext context, int i) {
    final ExerciseDef ex = _rx(kExercises[i]);
    final bool selected = i == _exIndex;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _selectExercise(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? kIce : kSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? kPrimary : kBorder, width: selected ? 2 : 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: selected ? kPrimary : kIce,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(ex.icon, color: selected ? Colors.white : kAccent, size: tbIcon(context, 24)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(ex.nameL, style: TextStyle(fontWeight: FontWeight.w800, color: kInk, fontSize: 15)),
                        TagChip(text: txf('Target: {0}°', <Object?>[ex.target.round()]), color: kGreen),
                        if (_isPrescribed(ex.id)) TagChip(text: tx('Prescribed by Therapist'), color: kViolet),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(txf('{0} · tolerance ±{1}°', <Object?>[ex.measureL, ex.tolerance.round()]),
                        style: TextStyle(color: kMuted, fontSize: 12.5)),
                    if (selected) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(ex.descriptionL, style: TextStyle(color: kInk, fontSize: 13, height: 1.35)),
                    ],
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle, color: kPrimary, size: tbIcon(context, 22)),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------- camera viewport
  Widget _overlay(Widget child) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xB30A1424),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: child,
    );
  }

  /// Compact, high-contrast status bar shown UNDER the camera on phones (angle gauge + reps), so these
  /// overlays never cover the patient's body inside the small viewport.
  Widget _mobileStatusBar(ExerciseDef ex, bool inZoneNow) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1424),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                CustomPaint(
                  size: const Size(64, 64),
                  painter: AngleGaugePainter(angle: _angle, rest: ex.rest, target: ex.target, tolerance: ex.tolerance),
                ),
                Text('${_angle.round()}°',
                    style: TextStyle(
                        color: inZoneNow ? kGreenBright : Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(ex.measureL.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kCyan, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
                Text(txf('Target {0}° ±{1}°', <Object?>[ex.target.round(), ex.tolerance.round()]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(tx('REPS'), style: TextStyle(color: kCyan, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
              Text('$_reps / $_targetReps',
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, height: 1.1)),
              Text(txf('Optimal: {0}', <Object?>[_goodReps]),
                  style: TextStyle(color: kGreenBright, fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCamera(BuildContext context) {
    final ExerciseDef ex = _ex;
    final bool isMobile = MediaQuery.sizeOf(context).width < 600;
    final bool lost = _running && !_connecting && !_personVisible;
    final Color border = lost
        ? kAmber
        : (_status == null ? const Color(0xFF334155) : (_status! ? kGreenBright : kRedBright));
    final Color live = _status == null ? kCyan : (_status! ? kGreenBright : kRedBright);
    final String statusText;
    if (_running) {
      if (_connecting) {
        statusText = tx('📷 Starting camera…');
      } else if (lost) {
        statusText = tx('👤 Step into frame');
      } else if (_status == null) {
        statusText = tx('⏳ Tracking…');
      } else {
        statusText = _status! ? tx('🟢 Optimal Posture') : tx('🔴 Adjust Posture');
      }
    } else {
      statusText = _status == null
          ? tx('⚪ Ready — press Start Set')
          : (_status! ? tx('🟢 Optimal Posture') : tx('🔴 Adjust Posture'));
    }
    final double accuracy = _reps == 0 ? 0 : _goodReps / _reps * 100;
    final bool tracking = _running && !_connecting;
    final bool framingBad = tracking && (_framing == 'too_close' || _framing == 'low_light');
    final bool showCorrection = tracking && _status == false && _correction != null;
    final bool inZoneNow = (_angle - ex.target).abs() <= ex.tolerance;
    String? holdLabel;
    if (tracking && _repActive) {
      if (_repHeld) {
        holdLabel = tx('✓ Held — return slowly');
      } else if (_holdStart != null) {
        final int msLeft = _holdMsReq - DateTime.now().difference(_holdStart!).inMilliseconds;
        final int secLeft = clampI((msLeft / 1000).ceil(), 1, _holdSecs < 1 ? 1 : _holdSecs);
        holdLabel = txf('Hold: {0}s...', <Object?>[secLeft]);
      }
    }

    return Panel(
      title: tx('AI Camera Coach'),
      icon: Icons.videocam,
      trailing: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: <Widget>[
          if (_isPrescribed(ex.id)) TagChip(text: tx('Prescribed by Therapist'), color: kViolet),
          TagChip(text: _running ? tx('● LIVE') : tx('■ STANDBY'), color: _running ? kRed : kMuted),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AspectRatio(
            aspectRatio: isMobile ? 4 / 3 : 16 / 10,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              decoration: BoxDecoration(
                color: kViewport,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border, width: 5),
                boxShadow: <BoxShadow>[
                  BoxShadow(color: border.withAlpha(110), blurRadius: 22, spreadRadius: 1),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: _running
                          ? const HtmlElementView(viewType: kMediaPipeViewType)
                          : CustomPaint(
                              painter: PosePainter(
                                kind: ex.kind,
                                angle: _angle,
                                target: ex.target,
                                statusColor: live,
                                scan: -1,
                              ),
                            ),
                    ),
                    if (_connecting)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Container(
                            color: const Color(0xCC0A1424),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                SizedBox(
                                  width: 36,
                                  height: 36,
                                  child: CircularProgressIndicator(strokeWidth: 3.5, color: kCyan),
                                ),
                                SizedBox(height: 12),
                                Text(tx('Starting camera… allow access if your browser asks'),
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (lost)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Center(
                            child: _overlay(Text(
                              tx('No person detected — stand 2–3 m back with your whole body in frame'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: kAmber, fontWeight: FontWeight.w800, fontSize: 13),
                            )),
                          ),
                        ),
                      ),
                    Positioned(
                      top: isMobile ? 6 : 12,
                      left: isMobile ? 6 : 12,
                      right: isMobile ? 96 : null,
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 12, vertical: isMobile ? 4 : 7),
                          decoration: BoxDecoration(color: border, borderRadius: BorderRadius.circular(30)),
                          child: Text(statusText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Colors.white, fontWeight: FontWeight.w800, fontSize: isMobile ? 11 : 13)),
                        ),
                      ),
                    ),
                    Positioned(
                      top: isMobile ? 6 : 12,
                      right: isMobile ? 6 : 12,
                      child: _overlay(Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            isMobile
                                ? (_running ? tx('● REC') : tx('Standby'))
                                : (_running ? tx('● REC · MediaPipe Pose') : tx('MediaPipe Pose · Standby')),
                            style: TextStyle(
                              color: _running ? kRedBright : Colors.white70,
                              fontWeight: FontWeight.w800,
                              fontSize: isMobile ? 10 : 11,
                            ),
                          ),
                          if (tracking && _personVisible && (_activeSide == 'left' || _activeSide == 'right')) ...<Widget>[
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: kCyan.withAlpha(60),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: kCyan),
                              ),
                              child: Text(
                                txf('Side: {0}', <Object?>[_activeSide == 'left' ? tx('Left') : tx('Right')]),
                                style: const TextStyle(color: kCyan, fontWeight: FontWeight.w800, fontSize: 10.5),
                              ),
                            ),
                          ],
                        ],
                      )),
                    ),
                    if (framingBad || showCorrection)
                      Positioned(
                        top: isMobile ? 40 : 56,
                        left: isMobile ? 6 : 12,
                        right: isMobile ? 6 : 12,
                        child: IgnorePointer(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (framingBad)
                                Container(
                                  margin: EdgeInsets.only(bottom: showCorrection ? 8 : 0),
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xF2B45309),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: kAmber, width: 2),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(_framing == 'too_close' ? Icons.zoom_out_map : Icons.light_mode,
                                          color: Colors.white, size: 20),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          _framing == 'too_close'
                                              ? tx('Too close — step back 1–2 m so your whole body fits in the frame.')
                                              : tx('Low light — turn on a light in front of you or face a window so I can track you.'),
                                          style: const TextStyle(
                                              color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (showCorrection)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: kRed.withAlpha(235),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      const Icon(Icons.record_voice_over, color: Colors.white, size: 20),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(_correction!,
                                            style: const TextStyle(
                                                color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (_safetyBannerActive && _maxSafe != null)
                      Positioned(
                        top: 10,
                        left: 12,
                        right: 12,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: kRed.withAlpha(240),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 22),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      trG('Stop! Do not exceed your safe limit of ${_maxSafe!.round()}°',
                                          'توقف! لا تتجاوز الحد الآمن ${_maxSafe!.round()} درجة'),
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (holdLabel != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: isMobile ? 12 : 118,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                              decoration: BoxDecoration(
                                color: kGreen.withAlpha(235),
                                borderRadius: BorderRadius.circular(30),
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: Text(holdLabel,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
                            ),
                          ),
                        ),
                      ),
                    if (!isMobile)
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: _overlay(Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          SizedBox(
                            width: 92,
                            height: 92,
                            child: Stack(
                              alignment: Alignment.center,
                              children: <Widget>[
                                CustomPaint(
                                  size: const Size(92, 92),
                                  painter: AngleGaugePainter(
                                    angle: _angle,
                                    rest: ex.rest,
                                    target: ex.target,
                                    tolerance: ex.tolerance,
                                  ),
                                ),
                                Text('${_angle.round()}°',
                                    style: TextStyle(
                                        color: inZoneNow ? kGreenBright : Colors.white,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(ex.measureL.toUpperCase(),
                                  style: const TextStyle(
                                      color: kCyan, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
                              Text(txf('Target {0}° ±{1}°', <Object?>[ex.target.round(), ex.tolerance.round()]),
                                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
                            ],
                          ),
                        ],
                      )),
                    ),
                    if (!isMobile)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: _overlay(Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(tx('REPS'),
                              style: TextStyle(color: kCyan, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
                          Text('$_reps / $_targetReps',
                              style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, height: 1.1)),
                          Text(txf('Optimal: {0}', <Object?>[_goodReps]),
                              style: const TextStyle(color: kGreenBright, fontSize: 11, fontWeight: FontWeight.w700)),
                        ],
                      )),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isMobile) _mobileStatusBar(ex, inZoneNow),
          const SizedBox(height: 8),
          Text(
            tx('Live feed: pose is analysed in your browser with MediaPipe. Stand 2–3 m from the camera with your whole body ' 'visible; reps are counted automatically each time you return to the starting position.'),
            style: TextStyle(color: kMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: clampD(_reps / _targetReps, 0, 1),
              minHeight: 10,
              backgroundColor: kIce,
              color: kPrimary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              MetricTile(label: tx('Live angle'), value: '${_angle.round()}°', icon: Icons.straighten),
              MetricTile(label: tx('Target'), value: '${ex.target.round()}°', icon: Icons.flag),
              MetricTile(
                label: tx('Last peak'),
                value: _lastPeak == null ? '—' : '${_lastPeak!.round()}°',
                icon: Icons.trending_up,
              ),
              MetricTile(
                label: tx('Form accuracy'),
                value: _reps == 0 ? '—' : '${accuracy.round()}%',
                icon: Icons.verified,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              FilledButton.icon(
                onPressed: _running ? _pause : _start,
                icon: Icon(_running ? Icons.pause_circle : Icons.play_circle),
                label: Text(_running
                    ? tx('Pause Set')
                    : (_reps > 0 && _reps < _targetReps ? tx('Resume Set') : tx('Start Set'))),
              ),
              FilledButton.icon(
                onPressed: () => _resetSet(),
                icon: const Icon(Icons.restart_alt),
                label: Text(tx('Reset Set')),
              ),
              OutlinedButton.icon(
                onPressed: (_running && !_connecting && _hasReading && !_baselineMode) ? _markPainAngle : null,
                icon: const Icon(Icons.healing),
                label: Text(trG('Mark Pain Angle', 'تسجيل زاوية الألم')),
              ),
              if (kUnilateralKinds.contains(ex.kind))
                OutlinedButton.icon(
                  onPressed: (_baselineMode && _running) || _connecting || _saving || (!_baselineMode && _running)
                      ? null
                      : _startBaseline,
                  icon: const Icon(Icons.compare_arrows),
                  label: Text(_baselineMode
                      ? trG('Healthy side: $_reps / 3 reps', 'الجانب السليم: $_reps / 3 تكرارات')
                      : trG('Record Healthy Side Baseline', 'تسجيل خط أساس الجانب السليم')),
                ),
            ],
          ),
          if (_painAngles.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(trG('Pain angles this set: ${painAnglesText(_painAngles)}', 'زوايا الألم في هذه المجموعة: ${painAnglesText(_painAngles)}'),
                style: TextStyle(color: kRed, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
          if (ProfileScope.of(context).healthyBaselines[ex.id] != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
                trG('Healthy-side baseline: ${ProfileScope.of(context).healthyBaselines[ex.id]!.round()}° (used for your Limb Symmetry Index)',
                    'خط أساس الجانب السليم: ${ProfileScope.of(context).healthyBaselines[ex.id]!.round()} درجة (يُستخدم لمؤشر التماثل)'),
                style: TextStyle(color: kMuted, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------ voice coach
  Widget _buildCoach(BuildContext context) {
    final Color accent = _status == null ? kCyan : (_status! ? kGreenBright : kRedBright);
    final bool speaking = _running && _voiceOn;
    return Panel(
      title: tx('Voice Coach'),
      icon: Icons.record_voice_over,
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: <Widget>[
            FilledButton.icon(
              onPressed: _toggleTalk,
              icon: Icon(_talking ? Icons.mic : Icons.mic_none),
              label: Text(_talking ? trG('Stop Coach', 'إيقاف المدرب') : tx('Talk to Coach')),
            ),
            FilledButton.icon(
              onPressed: () => setState(() {
                _voiceOn = !_voiceOn;
                if (!_voiceOn) {
                  try {
                    _tts.stop();
                  } catch (_) {}
                  browserSpeechCancel();
                } else {
                  _speak(tx('Voice coach is on.'));
                }
              }),
              icon: Icon(_voiceOn ? Icons.volume_up : Icons.volume_off),
              label: Text(_voiceOn ? tx('Coach On') : tx('Muted')),
            ),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: <Color>[Color(0xFF0F172A), Color(0xFF1E3A8A)]),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: accent.withAlpha(150), width: 2),
            ),
            child: Row(
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: speaking ? kCyan.withAlpha(60) : const Color(0x22FFFFFF),
                    border: Border.all(color: kCyan, width: speaking ? 3 : 1),
                  ),
                  child: Icon(_voiceOn ? Icons.graphic_eq : Icons.mic_off, color: Colors.white, size: tbIcon(context, 26)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _voiceOn ? tx('COACH SAYS · SPOKEN + LIVE CAPTIONS') : tx('COACH MUTED'),
                        style: const TextStyle(color: kCyan, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _voiceOn ? '“$_coachMsg”' : tx('Tap “Muted” to turn live coaching back on.'),
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_talking) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: kSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kCyan, width: 1.5),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.hearing, color: kPrimary, size: tbIcon(context, 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _speechBuffer.isNotEmpty
                          ? '“$_speechBuffer${_voiceInterim.isNotEmpty ? ' $_voiceInterim' : ''}…”'
                          : _voiceActivity == 'hearing'
                          ? (_voiceInterim.isNotEmpty ? '“$_voiceInterim…”' : trG('Hearing you…', 'أسمعك…'))
                          : _voiceActivity == 'processing'
                              ? trG('Understanding what you said…', 'أفهم ما قلته…')
                              : (_heard.isEmpty
                                  ? tx('Listening… say “start”, “pause”, “reset”, “pain 5” or ask a question.')
                                  : txf('You said: “{0}”', <Object?>[_heard])),
                      style: TextStyle(color: kInk, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: trG('Stop speaking', 'إيقاف الكلام'),
                    onPressed: _stopSpeaking,
                    icon: Icon(Icons.volume_off, color: kPrimary, size: tbIcon(context, 20)),
                  ),
                ],
              ),
            ),
          ],
          if (_voiceOn && _coachLog.length > 1) ...<Widget>[
            const SizedBox(height: 12),
            Text(tx('Recent cues'), style: TextStyle(color: kMuted, fontSize: 12, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final String m in _coachLog.skip(1).take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.chevron_right, size: tbIcon(context, 18), color: kMuted),
                    Expanded(child: Text(m, style: TextStyle(color: kMuted, fontSize: 13))),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------- pain scale
  Widget _buildPainAdaptBanner(BuildContext context) {
    final int? idx = _easierIndex();
    final ExerciseDef? easier = idx == null ? null : _rx(kExercises[idx]);
    final String headline = easier == null
        ? txf('Your pain is {0}/10 and you are already on the gentlest option for this joint. Consider resting now.', <Object?>[_pain.round()])
        : txf('Your pain is {0}/10 — want to ease off? I can switch you to a gentler exercise: ' '{1} (target {2}°).', <Object?>[_pain.round(), easier.nameL, easier.target.round()]);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSoftAmber,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kAmber, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.health_and_safety, color: kAmberText, size: tbIcon(context, 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(headline,
                    style: TextStyle(color: kInk, fontSize: 14, fontWeight: FontWeight.w800, height: 1.35)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tx('One tap, or say “yes” / “آه”, or nod your head to confirm.'),
            style: TextStyle(color: kAmberText, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              FilledButton.icon(
                onPressed: _applyPainAdapt,
                icon: Icon(easier == null ? Icons.self_improvement : Icons.trending_down),
                label: Text(easier == null ? tx('Rest now') : tx('Yes, reduce intensity')),
              ),
              FilledButton(
                onPressed: () => setState(() => _painAdaptDismissed = true),
                child: Text(tx('Not now')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPain(BuildContext context, UserProfile me) {
    final int pain = _pain.round();
    final Color pc = painColor(pain);
    final bool redFlag = pain >= 8;
    final String summary = _reps == 0
        ? tx('No reps recorded yet — complete a set with the AI Camera Coach first.')
        : txf('This set: {0} reps · {1} optimal · avg peak ' '{2}° ' '(target {3}°)', <Object?>[_reps, _goodReps, (_peaks.fold<double>(0, (double a, double b) => a + b) / _peaks.length).round(), _ex.target.round()]);

    return Panel(
      title: tx('Post-Exercise Pain Scale'),
      icon: Icons.monitor_heart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(tx('How intense is your pain right now?'),
                        style: TextStyle(fontWeight: FontWeight.w700, color: kInk, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(painDescriptor(pain), style: TextStyle(color: pc, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: pc),
                child: Text('$pain', style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Slider(
            value: _pain,
            min: 1,
            max: 10,
            divisions: 9,
            label: '$pain / 10',
            activeColor: pc,
            inactiveColor: kSoft,
            onChanged: (double v) => setState(() {
              _pain = v;
              final int r = v.round();
              if (r != 6 && r != 7) _painAdaptDismissed = false; // re-arm the banner next time it is 6–7
            }),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(tx('1 · No pain'), style: TextStyle(color: kMuted, fontSize: 12)),
                Text(tx('5 · Moderate'), style: TextStyle(color: kMuted, fontSize: 12)),
                Text(tx('10 · Worst'), style: TextStyle(color: kMuted, fontSize: 12)),
              ],
            ),
          ),
          if (_painAdaptActive) ...<Widget>[
            const SizedBox(height: 12),
            _buildPainAdaptBanner(context),
          ],
          if (_queuedEasier != null) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kSoftGreen,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kGreen),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.trending_down, color: kGreen, size: tbIcon(context, 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      txf('Queued: after you save this session you will switch to {0}.', <Object?>[_rx(kExercises[_queuedEasier!]).nameL]),
                      style: TextStyle(color: kInk, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(tx('Symptoms (tap all that apply)'), style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String sym in kSymptoms)
                FilterChip(
                  label: Text(tx(sym)),
                  selected: _symptoms.contains(sym),
                  onSelected: (bool v) => setState(() {
                    if (v) {
                      _symptoms.add(sym);
                    } else {
                      _symptoms.remove(sym);
                    }
                  }),
                  selectedColor: kPrimary,
                  checkmarkColor: Colors.white,
                  backgroundColor: kPanelBg,
                  labelStyle: TextStyle(
                    color: _symptoms.contains(sym) ? Colors.white : kInk,
                    fontWeight: FontWeight.w600,
                  ),
                  side: BorderSide(color: _symptoms.contains(sym) ? kPrimary : kBorder),
                ),
            ],
          ),
          if (redFlag) ...<Widget>[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kRed,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Color(0x66DC2626), blurRadius: 18, offset: Offset(0, 6)),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.warning_amber_rounded, color: Colors.white, size: tbIcon(context, 32)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tx('⚠️ RED FLAG ALERT: Severe pain detected! Saving this session sends an urgent alert to your therapist.'),
                          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900, height: 1.3),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tx('Stop the exercise and rest. If you also have chest pain, sudden numbness, calf swelling ' 'or breathing difficulty, call emergency services immediately.'),
                          style: TextStyle(color: Colors.white, fontSize: 13, height: 1.35),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tx('🚨 The alert is delivered in real time the moment you press “Save Session”.'),
                          style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: kIce, borderRadius: BorderRadius.circular(12)),
            child: Text(summary, style: TextStyle(color: kInk, fontSize: 13)),
          ),
          const SizedBox(height: 14),
          Text(tx('Post-Session Difficulty'), style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String d in kDifficulties)
                choicePill(
                  label: d,
                  selected: _difficulty == d,
                  onTap: _saving ? null : () => setState(() => _difficulty = d),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tx('Your next session plan is adjusted automatically based on your pain and difficulty ratings.'),
            style: TextStyle(color: kMuted, fontSize: 12),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _saveSession,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                    )
                  : const Icon(Icons.save_alt),
              label: Text(_saving ? tx('Saving…') : tx('Save Session')),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            txf('Saving adds +1 to your 🔥 streak (currently {0}), checks for new reward badges and syncs your data to the cloud.', <Object?>[me.effectiveStreak]),
            textAlign: TextAlign.center,
            style: TextStyle(color: kMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// PATIENT TAB 2 — PROGRESS DASHBOARD & APPOINTMENT BOOKING (live Firestore)
// =============================================================================

/// Green >= 90 %, amber 80-89 %, red < 80 % of the healthy side.
Color lsiColor(double v) => v >= 90 ? kGreen : (v >= 80 ? kAmberText : kRed);

/// "Knee Squat · Symmetry (LSI): 88% of healthy side"
Widget lsiPill(String exerciseId, double v) =>
    TagChip(text: '${exerciseById(exerciseId).nameL} · ${lsiText(v)}', color: lsiColor(v));

/// Weekly Clinical Functional Check-in (PROMs): 5 quick questions, saved to users/{uid}/proms.
class PromCard extends StatefulWidget {
  const PromCard({super.key, required this.uid});

  final String uid;

  @override
  State<PromCard> createState() => _PromCardState();
}

class _PromCardState extends State<PromCard> {
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream = Repo.promsStream(widget.uid);
  String _joint = 'Knee';
  List<int?> _answers = List<int?>.filled(5, null);
  bool _saving = false;

  PromDef get _def => kProms[_joint]!;

  void _pickJoint(String j) => setState(() {
        _joint = j;
        _answers = List<int?>.filled(kProms[j]!.questions.length, null);
      });

  Future<void> _save() async {
    if (_answers.any((int? a) => a == null)) {
      showTbSnack(context, trG('Please answer all 5 questions.', 'يرجى الإجابة عن الأسئلة الخمسة كلها.'), icon: Icons.info_outline);
      return;
    }
    final List<int> ans = _answers.map((int? a) => a!).toList();
    final double score = promScore(ans);
    setState(() => _saving = true);
    try {
      await Repo.saveProm(uid: widget.uid, joint: _joint, instrument: _def.instrument, score: score, answers: ans);
      if (!mounted) return;
      setState(() => _answers = List<int?>.filled(_def.questions.length, null));
      showTbSnack(context, trG('Check-in saved: ${score.round()}% function', 'تم حفظ التقييم: ${score.round()}% وظيفة'),
          color: kGreen, icon: Icons.fact_check);
    } catch (e) {
      if (mounted) {
        showTbSnack(context, txf('Could not save your session: {0}', <Object?>[friendlyError(e, where: 'prom')]),
            color: kRed, icon: Icons.cloud_off);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PromDef def = _def;
    return Panel(
      title: trG('Clinical Functional Check-in (PROMs)', 'تقييم وظيفي سريري (PROMs)'),
      icon: Icons.fact_check,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _stream,
            builder: (BuildContext c, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
              if (!snap.hasData || snap.data!.docs.isEmpty) return const SizedBox.shrink();
              final List<PromEntry> list = sortedProms(snap.data!.docs.map(PromEntry.fromDoc).toList());
              final PromEntry last = list.first;
              final bool due = DateTime.now().difference(last.time).inDays >= 7;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    TagChip(
                        text: trG('Latest: ${last.score.round()}% · ${last.instrument}', 'الأحدث: ${last.score.round()}% · ${last.instrument}'),
                        color: kPrimary),
                    Text(list.take(6).map((PromEntry e) => '${e.score.round()}%').toList().reversed.join(' → '),
                        style: TextStyle(color: kMuted, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    if (due) TagChip(text: trG('Weekly check-in due', 'حان موعد التقييم الأسبوعي'), color: kAmberText),
                  ],
                ),
              );
            },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String j in kPromJoints) choicePill(label: tx(j), selected: _joint == j, onTap: () => _pickJoint(j)),
            ],
          ),
          const SizedBox(height: 10),
          Text(def.name, style: TextStyle(color: kInk, fontWeight: FontWeight.w900, fontSize: 15)),
          Text(trG('0 = no difficulty … 4 = extreme / unable. Score: 100% = full function.', '0 = لا صعوبة … 4 = شديد جداً / لا أستطيع. النتيجة: 100% = وظيفة كاملة.'),
              style: TextStyle(color: kMuted, fontSize: 12)),
          const SizedBox(height: 10),
          for (int i = 0; i < def.questions.length; i++) ...<Widget>[
            Text('${i + 1}. ${def.questions[i].text}', style: TextStyle(color: kInk, fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (int v = 0; v < 5; v++)
                  choicePill(
                    label: '$v · ${trG(kPromScaleEn[v], kPromScaleAr[v])}',
                    selected: _answers[i] == v,
                    onTap: () => setState(() => _answers[i] = v),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: Text(_saving ? tx('Saving…') : trG('Save check-in', 'حفظ التقييم')),
          ),
        ],
      ),
    );
  }
}

class ProgressTab extends StatefulWidget {
  const ProgressTab({super.key});

  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> {
  final List<DateTime> _days = clinicDays(6);
  int _dayIndex = 0;
  String? _slot;
  String _visitType = kVisitTypes.first;
  bool _booking = false;

  // Streams are created once so Firestore listeners are not re-attached on every rebuild.
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _sessionsStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _myApptStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _takenStream;

  @override
  void initState() {
    super.initState();
    final String uid = ProfileScope.read(context).uid;
    _sessionsStream = Repo.mySessions(uid).snapshots();
    _myApptStream = Repo.myAppointments(uid).snapshots();
    _takenStream = Repo.appointmentsOnDays(_days.map(dateKey).toList()).snapshots();
  }

  Future<void> _book(UserProfile me) async {
    if (_booking) return;
    final DateTime day = _days[_dayIndex];
    final String? slot = _slot;
    if (slot == null) return;
    setState(() => _booking = true);
    try {
      final List<BadgeDef>? newly = await Repo.bookAppointment(me, day, slot, _visitType);
      if (!mounted) return;
      if (newly == null) {
        showTbSnack(context, tx('That slot was just taken — please choose another time.'), color: kRed, icon: Icons.error_outline);
        return;
      }
      setState(() => _slot = null);
      showTbSnack(context, txf('Booked {0} at {1} — sent to your therapist\'s schedule.', <Object?>[fmtDay(day), slot]),
          color: kGreen, icon: Icons.event_available);
      if (newly.isNotEmpty) {
        await showBadgeDialog(context, newly);
      }
    } catch (e) {
      if (mounted) showTbSnack(context, txf('Could not book the appointment: {0}', <Object?>[friendlyError(e, where: 'book')]), color: kRed, icon: Icons.cloud_off);
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile me = ProfileScope.of(context);
    return streamList<SessionLog>(
      stream: _sessionsStream,
      map: SessionLog.fromDoc,
      builder: (BuildContext c1, List<SessionLog> sessions) => streamList<Appointment>(
        stream: _myApptStream,
        map: Appointment.fromDoc,
        builder: (BuildContext c2, List<Appointment> mineAppts) => streamList<Appointment>(
          stream: _takenStream,
          map: Appointment.fromDoc,
          builder: (BuildContext c3, List<Appointment> taken) => _content(c3, me, sessions, mineAppts, taken),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, UserProfile me, List<SessionLog> sessions, List<Appointment> mineAppts,
      List<Appointment> taken) {
    final bool wide = MediaQuery.sizeOf(context).width >= 1100;
    final List<SessionLog> mine = sessionsOf(sessions, me.uid);

    final Widget left = Column(
      children: <Widget>[
        _snapshot(context, me, mine),
        kGap,
        ..._lsiSection(context, me, mine),
        _badges(context, me),
        kGap,
        _baselinePanel(context, mine),
        kGap,
        _romPanel(context, mine),
        kGap,
        PromCard(uid: me.uid),
      ],
    );
    final Widget right = Column(
      children: <Widget>[
        _bookingPanel(context, me, taken),
        kGap,
        _myAppointments(context, mineAppts),
        kGap,
        _recent(context, mine),
      ],
    );

    return PageScroll(
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 6, child: left),
                const SizedBox(width: 20),
                Expanded(flex: 5, child: right),
              ],
            )
          : Column(children: <Widget>[left, kGap, right]),
    );
  }


  /// Limb Symmetry Index pills (only when a healthy-side baseline exists for an exercise with sessions).
  List<Widget> _lsiSection(BuildContext context, UserProfile me, List<SessionLog> mine) {
    final Map<String, double> lsi = lsiByExercise(me.healthyBaselines, mine);
    if (lsi.isEmpty) return const <Widget>[];
    return <Widget>[
      Panel(
        title: trG('Limb Symmetry Index (LSI)', 'مؤشر تماثل الأطراف (LSI)'),
        icon: Icons.balance,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[for (final MapEntry<String, double> e in lsi.entries) lsiPill(e.key, e.value)],
        ),
      ),
      kGap,
    ];
  }

  // ------------------------------------------------ baseline vs. current ROM
  Widget _baselinePanel(BuildContext context, List<SessionLog> mine) {
    const List<String> joints = <String>['Neck', 'Spine', 'Shoulder', 'Knee', 'Elbow', 'Hand'];
    final List<Widget> rows = <Widget>[];
    for (final String j in joints) {
      final List<SessionLog> js = mine.where((SessionLog s) => s.joint == j).toList();
      if (js.isEmpty) continue;
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 14));
      rows.add(_baselineRow(context, j, js.first.romPercent, js.last.romPercent, js.length));
    }
    return Panel(
      title: tx('Baseline vs. Current ROM'),
      icon: Icons.compare_arrows,
      child: rows.isEmpty
          ? Text(tx('Save a session to see how far your range of motion has improved since your very first one.'),
              style: TextStyle(color: kMuted))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ...rows,
                const SizedBox(height: 10),
                Text(tx('ROM % = average peak angle as a share of the target. Baseline = first-ever session for that joint.'),
                    style: TextStyle(color: kMuted, fontSize: 11.5)),
              ],
            ),
    );
  }

  Widget _baselineRow(BuildContext context, String joint, double base, double cur, int count) {
    final double gain = cur - base;
    final double rel = base <= 0 ? 0 : gain / base * 100;
    final Color gc = gain > 0.5 ? kGreen : (gain < -0.5 ? kRed : kMuted);
    final String gainText = '${gain >= 0 ? '+' : '−'}${gain.abs().round()}%';
    Widget bar(String label, double v, Color color) {
      return Row(
        children: <Widget>[
          SizedBox(width: 78, child: Text(tx(label), style: TextStyle(color: kMuted, fontSize: 12, fontWeight: FontWeight.w700))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: clampD(v / 100, 0, 1), minHeight: 12, backgroundColor: kIce, color: color),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 44,
            child: Text('${v.round()}%', textAlign: TextAlign.end, style: TextStyle(color: kInk, fontWeight: FontWeight.w800)),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kSoft, borderRadius: BorderRadius.circular(16), border: Border.all(color: kBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(tx(joint), style: TextStyle(color: kInk, fontWeight: FontWeight.w900, fontSize: 15))),
              TagChip(text: gainText, color: gc),
            ],
          ),
          const SizedBox(height: 8),
          bar('Baseline', base, kMuted),
          const SizedBox(height: 6),
          bar('Current', cur, kPrimary),
          const SizedBox(height: 6),
          Text(
            count < 2
                ? tx('Only one session so far — keep training to see your gain.')
                : txf('{0}{1}% vs. your baseline · {2} sessions', <Object?>[gain >= 0 ? '+' : '−', rel.abs().round(), count]),
            style: TextStyle(color: gc, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _snapshot(BuildContext context, UserProfile me, List<SessionLog> mine) {
    return Panel(
      title: tx('My Recovery Snapshot'),
      icon: Icons.emoji_events,
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: <Widget>[
          KpiCard(icon: Icons.local_fire_department, label: tx('Day streak'), value: '${me.effectiveStreak}', color: kOrange, width: 190),
          KpiCard(icon: Icons.event_note, label: tx('Sessions logged'), value: '${mine.length}', width: 190),
          KpiCard(
            icon: Icons.verified,
            label: tx('Optimal-form reps'),
            value: '${optimalRepsOf(mine)}',
            color: kGreen,
            width: 190,
          ),
          KpiCard(
            icon: Icons.military_tech,
            label: tx('Badges unlocked'),
            value: '${kBadges.where((b) => me.badges.contains(b.id)).length}/${kBadges.length}',
            color: kViolet,
            width: 190,
          ),
        ],
      ),
    );
  }

  Widget _badges(BuildContext context, UserProfile me) {
    return Panel(
      title: tx('Achievement Badges'),
      icon: Icons.military_tech,
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: <Widget>[
          for (final BadgeDef b in kBadges) _badgeTile(context, b, me.badges.contains(b.id)),
        ],
      ),
    );
  }

  Widget _badgeTile(BuildContext context, BadgeDef b, bool unlocked) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
      return SizedBox(
      width: responsiveTileWidth(context, c.maxWidth, 176, spacing: 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: unlocked
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFFFFF7E0), Color(0xFFFFE8B0)],
                )
              : null,
          color: unlocked ? null : kSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: unlocked ? const Color(0xFFF5B942) : kBorder, width: unlocked ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Opacity(opacity: unlocked ? 1 : 0.35, child: Text(b.emoji, style: const TextStyle(fontSize: 30))),
                const Spacer(),
                Icon(
                  unlocked ? Icons.verified : Icons.lock_outline,
                  color: unlocked ? const Color(0xFFD97706) : kMuted,
                  size: tbIcon(context, 20),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // The unlocked tile keeps a light amber gradient in BOTH themes, so its text must stay dark.
            Text(tx(b.title),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: unlocked ? const Color(0xFF3B2A00) : kMuted)),
            const SizedBox(height: 4),
            Text(tx(b.description),
                style: TextStyle(color: unlocked ? const Color(0xFF6B4E00) : kMuted, fontSize: 12, height: 1.3)),
            const SizedBox(height: 8),
            Text(
              unlocked ? tx('UNLOCKED') : tx('LOCKED'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
                color: unlocked ? kAmberText : kMuted,
              ),
            ),
          ],
        ),
      ),
    );
    });
  }

  Widget _romPanel(BuildContext context, List<SessionLog> mine) {
    final Map<String, List<double>> weekly = weeklyRomFrom(mine);
    return Panel(
      title: tx('Weekly Range of Motion'),
      icon: Icons.show_chart,
      trailing: TagChip(text: tx('Last 7 days'), color: kPrimary),
      child: Column(
        children: <Widget>[
          for (final ExerciseDef ex in kExercises) _romRow(context, weekly, ex),
        ],
      ),
    );
  }

  Widget _romRow(BuildContext context, Map<String, List<double>> weekly, ExerciseDef ex) {
    final List<double> values = weekly[ex.id] ?? List<double>.filled(7, 0);
    final double best = values.fold<double>(0, (double a, double b) => b > a ? b : a);
    final DateTime now = DateTime.now();
    final Color barColor = best >= 90 ? kGreen : kPrimary;
    final double chartHeight = AppScope.of(context).isSeniorMode ? 118 : 96;

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(ex.icon, size: tbIcon(context, 20), color: kNavy),
              const SizedBox(width: 8),
              Expanded(child: Text(ex.nameL, style: TextStyle(fontWeight: FontWeight.w800, color: kInk))),
              Text(
                best == 0 ? tx('No data yet') : txf('Best {0}% of {1}°', <Object?>[best.round(), ex.target.round()]),
                style: TextStyle(color: barColor, fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: clampD(best / 100, 0, 1),
              minHeight: 10,
              backgroundColor: kIce,
              color: barColor,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: chartHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: <Widget>[
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Tooltip(
                                message: values[i] == 0 ? tx('No session') : txf('{0}% of target', <Object?>[values[i].round()]),
                                child: FractionallySizedBox(
                                  heightFactor: clampD(values[i] / 110, 0.04, 1),
                                  widthFactor: 1,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                      gradient: LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: values[i] == 0
                                            ? const <Color>[Color(0xFFE2E8F0), Color(0xFFE2E8F0)]
                                            : (i == 6
                                                ? const <Color>[kNavy, kBlue]
                                                : const <Color>[kBlue, kSky]),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            i == 6 ? tx('Today') : kWd[now.subtract(Duration(days: 6 - i)).weekday - 1],
                            style: TextStyle(
                              fontSize: 11,
                              color: i == 6 ? kNavy : kMuted,
                              fontWeight: i == 6 ? FontWeight.w900 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isTaken(List<Appointment> taken, DateTime day, String slot) =>
      taken.any((Appointment a) => sameDay(a.date, day) && a.slot == slot);

  Widget _bookingPanel(BuildContext context, UserProfile me, List<Appointment> taken) {
    final DateTime day = _days[_dayIndex];
    return Panel(
      title: tx('Book a Clinic Appointment'),
      icon: Icons.event_available,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(tx('Synced live with your therapist\'s schedule · clinic closed on Fridays.'),
              style: TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 16),
          Text(tx('1 · Choose a day'), style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (int i = 0; i < _days.length; i++)
                choicePill(
                  label: '${kWd[_days[i].weekday - 1]} ${_days[i].day} ${kMo[_days[i].month - 1]}',
                  selected: i == _dayIndex,
                  onTap: () => setState(() {
                    _dayIndex = i;
                    _slot = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(tx('2 · Choose a time'), style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String slot in kTimeSlots)
                choicePill(
                  label: _isTaken(taken, day, slot) ? txf('{0} · Booked', <Object?>[slot]) : slot,
                  selected: _slot == slot,
                  onTap: _isTaken(taken, day, slot) ? null : () => setState(() => _slot = slot),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(tx('3 · Visit type'), style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String type in kVisitTypes)
                choicePill(
                  label: type,
                  selected: _visitType == type,
                  onTap: () => setState(() => _visitType = type),
                ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: (_slot == null || _booking) ? null : () => _book(me),
              icon: _booking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                    )
                  : const Icon(Icons.check_circle),
              label: Text(_booking
                  ? tx('Booking…')
                  : (_slot == null ? tx('Select a time slot to book') : txf('Book {0} · {1}', <Object?>[fmtDay(day), _slot]))),
            ),
          ),
        ],
      ),
    );
  }

  Widget _myAppointments(BuildContext context, List<Appointment> all) {
    final List<Appointment> mine = upcomingOf(all);
    return Panel(
      title: tx('My Upcoming Appointments'),
      icon: Icons.event,
      child: mine.isEmpty
          ? Text(
              tx('No appointments booked yet. Book a follow-up above to unlock the 📅 Planner badge.'),
              style: TextStyle(color: kMuted),
            )
          : Column(
              children: <Widget>[
                for (final Appointment a in mine)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.event_available, color: kPrimary, size: tbIcon(context, 26)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('${fmtDay(a.date)} · ${a.slot}',
                                  style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
                              Text(txf('{0} with your therapist', <Object?>[tx(a.type)]),
                                  style: TextStyle(color: kMuted, fontSize: 12.5)),
                              Text(
                                a.confirmed ? tx('✔ Confirmed by clinic') : tx('⏳ Awaiting clinic confirmation'),
                                style: TextStyle(
                                  color: a.confirmed ? kGreen : kAmberText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            try {
                              await Repo.cancelAppointment(a.id);
                            } catch (e) {
                              if (context.mounted) {
                                showTbSnack(context, txf('Could not cancel: {0}', <Object?>[friendlyError(e, where: 'cancel')]), color: kRed, icon: Icons.cloud_off);
                              }
                            }
                          },
                          child: Text(tx('Cancel')),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _recent(BuildContext context, List<SessionLog> mine) {
    final List<SessionLog> recent = mine.reversed.take(5).toList();
    return Panel(
      title: tx('My Recent Sessions'),
      icon: Icons.history,
      child: recent.isEmpty
          ? Text(tx('No sessions yet — complete a set in the AI Coach tab and press Save Session.'),
              style: TextStyle(color: kMuted))
          : Column(
              children: <Widget>[
                for (final SessionLog s in recent)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: painColor(s.pain), shape: BoxShape.circle),
                          child: Text('${s.pain}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(exNameL(s.exerciseName), style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
                              Text(
                                txf('{0} {1} · {2} reps · ROM {3}% · {4}% form', <Object?>[relDay(s.time), fmtTime(s.time), s.reps, s.romPercent.round(), s.formScore]),
                                style: TextStyle(color: kMuted, fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                        if (s.isCritical) TagChip(text: tx('RED FLAG'), color: kRed),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}


// =============================================================================
// PATIENT TAB 3 — AI REHAB CHATBOT (Groq REST) WITH EMERGENCY GUARD
// =============================================================================

class ChatRetry {
  const ChatRetry({required this.text, required this.images, required this.imageBytes, this.note});
  final String text;
  final List<String> images;
  final List<Uint8List> imageBytes;
  final String? note;
}

class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.fromUser,
    required this.time,
    this.imageBytes = const <Uint8List>[],
    this.note,
    this.retry,
  });
  final String text;
  final bool fromUser;
  final DateTime time;
  final List<Uint8List> imageBytes; // thumbnails shown in the bubble
  final String? note; // e.g. frame-based video disclosure
  final ChatRetry? retry; // set on error bubbles: enables the Retry button
  bool get urgent => text.startsWith('🚨');
}

/// True when [q] is about the patient's rehabilitation / exercises / pain (EN + AR). Only then is
/// private session data attached to the AI request.
bool looksRehabRelated(String q) {
  final String s = q.toLowerCase();
  const List<String> en = <String>[
    'rehab', 'physio', 'therapy', 'therapist', 'exercise', 'workout', 'my pain', 'pain', 'knee', 'shoulder',
    'elbow', 'spine', 'neck', 'back pain', 'injury', 'surgery', 'stretch', 'mobility', 'range of motion', 'rom',
    'reps', 'session', 'my progress', 'my plan', 'appointment', 'swelling', 'ice or heat', 'recovery', 'ligament', 'acl',
  ];
  const List<String> ar = <String>[
    'تمرين', 'تمارين', 'علاج طبيعي', 'العلاج الطبيعي', 'ألم', 'الم ', 'وجع', 'ركبة', 'الركبة', 'كتف', 'الكتف',
    'كوع', 'ظهر', 'الظهر', 'رقبة', 'عملية', 'إصابة', 'اصابة', 'جلسة', 'جلسات', 'تأهيل', 'تاهيل', 'معالج', 'موعد', 'ورم', 'تعافي',
  ];
  return en.any(s.contains) || ar.any(s.contains);
}

/// Cleans markdown from an AI answer but leaves fenced code blocks untouched.
String cleanAiKeepCode(String s) {
  final List<String> parts = s.split('```');
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < parts.length; i++) {
    if (i.isOdd) {
      out.write('```${parts[i]}```');
    } else {
      out.write(cleanAi(parts[i]));
    }
  }
  return out.toString().trim();
}


// ---- browser file helpers (dart:html only: no extra packages) ----

/// Opens the browser file picker. Returns an empty list when the person cancels.
Future<List<html.File>> pickBrowserFiles({required String accept, bool multiple = false}) {
  final Completer<List<html.File>> c = Completer<List<html.File>>();
  final html.FileUploadInputElement input = html.FileUploadInputElement()
    ..accept = accept
    ..multiple = multiple;
  input.style.display = 'none';
  html.document.body?.append(input);
  void done(List<html.File> f) {
    if (!c.isCompleted) c.complete(f);
    input.remove();
  }

  input.onChange.first.then((_) => done(List<html.File>.from(input.files ?? <html.File>[])));
  input.addEventListener('cancel', (html.Event _) => done(<html.File>[]));
  html.window.onFocus.first.then((_) {
    Future<void>.delayed(const Duration(milliseconds: 1500), () => done(<html.File>[]));
  });
  input.click();
  return c.future;
}

String _drawToJpegDataUrl(html.CanvasImageSource src, int w, int h, int maxSide) {
  final int big = w > h ? w : h;
  final double scale = big > maxSide ? maxSide / big : 1.0;
  final int cw = (w * scale).round() < 1 ? 1 : (w * scale).round();
  final int ch = (h * scale).round() < 1 ? 1 : (h * scale).round();
  final html.CanvasElement canvas = html.CanvasElement(width: cw, height: ch);
  final html.CanvasRenderingContext2D ctx = canvas.context2D;
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, cw, ch);
  ctx.drawImageScaled(src, 0, 0, cw, ch);
  return canvas.toDataUrl('image/jpeg', 0.85);
}

/// Decodes an image file in the browser, downsizes it (max side 1280 px) and returns a JPEG data URL.
Future<String> imageFileToDataUrl(html.File file) async {
  final String objUrl = html.Url.createObjectUrlFromBlob(file);
  try {
    final html.ImageElement img = html.ImageElement();
    final Completer<void> loaded = Completer<void>();
    img.onLoad.first.then((_) {
      if (!loaded.isCompleted) loaded.complete();
    });
    img.onError.first.then((_) {
      if (!loaded.isCompleted) loaded.completeError('This image could not be decoded.');
    });
    img.src = objUrl;
    await loaded.future.timeout(const Duration(seconds: 20));
    final int w = img.naturalWidth;
    final int h = img.naturalHeight;
    if (w <= 0 || h <= 0) throw 'This image has no readable size.';
    return _drawToJpegDataUrl(img, w, h, 1280);
  } finally {
    html.Url.revokeObjectUrl(objUrl);
  }
}

class VideoFrames {
  VideoFrames(this.frames, this.seconds);
  final List<String> frames;
  final double seconds;
}

/// Extracts [count] frames spread evenly across a video, in the browser. This is FRAME-based
/// analysis input: the AI never sees the whole video.
Future<VideoFrames> videoFileToFrames(html.File file, {int count = 3}) async {
  final String objUrl = html.Url.createObjectUrlFromBlob(file);
  try {
    final html.VideoElement v = html.VideoElement()
      ..muted = true
      ..preload = 'auto'
      ..src = objUrl;
    final Future<html.Event> meta = v.onLoadedMetadata.first;
    final Future<html.Event> err = v.onError.first;
    v.load();
    await Future.any<Object?>(<Future<Object?>>[
      meta,
      err.then((_) => throw 'This video format cannot be decoded by the browser.'),
    ]).timeout(const Duration(seconds: 20));
    final double dur = v.duration.toDouble();
    if (dur.isNaN || dur.isInfinite || dur <= 0) throw 'The video length could not be read.';
    final int vw = v.videoWidth;
    final int vh = v.videoHeight;
    if (vw <= 0 || vh <= 0) throw 'The video has no readable picture.';
    final List<String> frames = <String>[];
    for (int i = 0; i < count; i++) {
      final double t = dur * (i + 0.5) / count;
      final Future<html.Event> seeked = v.onSeeked.first;
      v.currentTime = t;
      await seeked.timeout(const Duration(seconds: 15));
      frames.add(_drawToJpegDataUrl(v, vw, vh, 960));
    }
    return VideoFrames(frames, dur);
  } finally {
    html.Url.revokeObjectUrl(objUrl);
  }
}

Uint8List dataUrlBytes(String url) => base64Decode(url.substring(url.indexOf(',') + 1));

class ChatAttachment {
  ChatAttachment({required this.name, required this.isVideo, required this.frames, this.seconds}) {
    bytes = frames.map(dataUrlBytes).toList();
  }
  final String name;
  final bool isVideo;
  final List<String> frames; // JPEG data URLs sent to the vision model
  final double? seconds;
  late final List<Uint8List> bytes;
}

const List<String> kFaqs = <String>[
  'How often should I do my exercises?',
  'Is pain normal after exercise?',
  'Should I use ice or heat?',
  "How do I know if I'm overdoing it?",
  'How should I warm up?',
  'When can I return to sport?',
  'How do I improve my knee bend?',
  'What are red-flag symptoms?',
];


class ChatTab extends StatefulWidget {
  const ChatTab({super.key});

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<ChatMessage> _messages = <ChatMessage>[];
  bool _typing = false;
  bool _preparing = false;
  String _progress = '';
  bool _rehabThread = false;
  final List<ChatAttachment> _attachments = <ChatAttachment>[];
  DateTime _lastAiCallAt = DateTime.fromMillisecondsSinceEpoch(0); // client-side rate limit

  /// Multi-turn history sent to the AI on every request (only successful turns are kept).
  final List<Map<String, dynamic>> _history = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    final UserProfile me = ProfileScope.read(context);
    _messages.add(ChatMessage(
      text: trG(
          "Hello ${me.firstName}! I'm your TherapyBuddy assistant. Ask me about your rehab, or about anything else — science, coding, writing, maths, everyday questions. You can also attach photos or a short video.",
          'مرحباً ${me.firstName}! أنا مساعد TherapyBuddy. اسألني عن تأهيلك أو عن أي موضوع آخر — علوم، برمجة، كتابة، رياضيات، أسئلة يومية. ويمكنك أيضاً إرفاق صور أو فيديو قصير.'),
      fromUser: false,
      time: DateTime.now(),
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _safetyRules() => '''
Safety rules you must always follow:
- You are not a doctor and cannot diagnose. Never recommend, name or dose any medication, supplement or injection; refer such questions to a doctor or pharmacist.
- Never change or replace a prescribed rehabilitation plan; for plan changes (load, reps, new exercises) tell the person to confirm with their therapist.
- Red flags (chest pain, breathing difficulty, calf pain/swelling, new numbness or tingling, fever, loss of bladder/bowel control, a fall, pain of 8/10 or more) mean: stop exercising and seek urgent medical care.
- Clearly separate general educational information from professional medical advice.
''';

  String _styleRules() => '''
Style: answer directly and naturally in the language the person writes in (Arabic or English; if they write Egyptian Arabic, reply in natural Egyptian Arabic; if they mix languages, mix naturally). Be thorough only when the question needs it. Do not use markdown headings or asterisks; use "•" for lists; put any code inside triple-backtick fences.
Capabilities: you can read images the person attaches. You can NOT create images or videos; if asked to, say so plainly and offer a written description or a prompt they can use elsewhere. Never claim to have done something you cannot do.
''';

  /// General assistant prompt. Private session data is fetched and attached ONLY for rehab-related questions.
  Future<String> _buildSystemPrompt({required bool rehab, ChatAttachment? media}) async {
    final StringBuffer sb = StringBuffer();
    sb.writeln("You are TherapyBuddy's general-purpose AI assistant. You answer questions on any topic (science, technology, programming, education, mathematics, history, writing, everyday questions) and you are also an expert in physiotherapy and rehabilitation. Do not steer unrelated questions toward physiotherapy.");
    sb.writeln(_safetyRules());
    sb.writeln(_styleRules());
    if (media != null && media.isVideo) {
      sb.writeln('The attached images are ${media.frames.length} frames sampled evenly from a ${media.seconds?.round() ?? '?'}-second video. You have NOT seen the whole video: say that this is a frame-based analysis, and do not claim to know what happened between frames.');
    } else if (media != null) {
      sb.writeln('The person attached ${media.frames.length} image(s). Base your answer on what is visible; say when something cannot be determined from the image.');
    }
    if (!rehab) return sb.toString();

    final UserProfile me = ProfileScope.read(context);
    List<SessionLog> recent = <SessionLog>[];
    try {
      recent = await Repo.recentSessions(me.uid, 5);
    } catch (_) {}
    // The patient's ACTUAL prescription (therapist / adaptive engine); library defaults only where none exists.
    final String plan = kExercises.map((ExerciseDef e) {
      final RehabRx? rx = me.rehabPlan[e.id];
      final double target = rx?.target ?? e.target;
      final int reps = rx?.reps ?? AdaptivePlanEngine.defaultReps;
      final bool prescribed = rx != null && (rx.target != null || rx.reps != null);
      final StringBuffer b = StringBuffer(
          '- ${e.name}: ${prescribed ? 'PRESCRIBED' : 'default'} target ${target.round()} deg (+/-${e.tolerance.round()}), $reps reps per set');
      if (rx?.sets != null) b.write(', ${rx!.sets} sets');
      if (rx?.holdSeconds != null) b.write(', hold ${rx!.holdSeconds}s');
      if (rx?.restSeconds != null) b.write(', rest ${rx!.restSeconds}s');
      if (rx?.maxSafeAngle != null) b.write(', hard safe limit ${rx!.maxSafeAngle!.round()} deg');
      return b.toString();
    }).join('\n');
    final Map<String, SessionLog> latestPerExercise = <String, SessionLog>{};
    for (final SessionLog s in recent) {
      latestPerExercise.putIfAbsent(s.exerciseName, () => s);
    }
    final List<String> targetLines = <String>[];
    latestPerExercise.forEach((String name, SessionLog s) {
      final ExerciseDef def = exerciseByName(name);
      final bool custom = (s.target - def.target).abs() > 0.5;
      targetLines.add(
          '- $name: prescribed target ${s.target.round()} deg${custom ? ' (CUSTOM — differs from the library default of ${def.target.round()} deg)' : ''}');
    });
    final List<String> redFlags = <String>[
      for (final SessionLog s in recent)
        if (s.pain >= 8 || s.symptoms.any((String x) => x == 'Numbness / tingling' || x == 'Sharp pain' || x == 'Instability'))
          '- ${fmtDateTime(s.time)} | ${s.exerciseName} | pain ${s.pain}/10 | ${s.symptoms.join(', ')}',
    ];
    final String peaks = recent.isEmpty
        ? 'No sessions yet.'
        : recent
            .map((SessionLog s) =>
                '- ${fmtDay(s.time)}: ${s.exerciseName} peak ${s.peakAngle.round()} deg / target ${s.target.round()} deg, ROM ${s.romPercent.round()}%, pain ${s.pain}/10')
            .join('\n');
    sb.writeln('''
This question concerns the patient's rehabilitation. The patient is ${me.name}. Use the live data below when relevant (progress, rising pain, custom targets) and never contradict it. Prioritise their prescribed programme.

Patient's exercise programme:
$plan

Most recent logged sessions (newest first, refreshed just now):
${describeSessions(recent)}

ROM % and peak angles per session:
$peaks

Prescribed targets currently in use:
${targetLines.isEmpty ? 'No custom targets logged — library defaults apply.' : targetLines.join('\n')}

Red flags in recent sessions:
${redFlags.isEmpty ? 'None recorded.' : redFlags.join('\n')}
''');
    if (kArabic) sb.writeln('The patient uses the Arabic interface: reply in Arabic unless they write in English.');
    return sb.toString();
  }

  /// Returns the answer or throws (the caller shows the real error and a Retry button).
  Future<String> _askAi(String text, List<String> images, ChatAttachment? media, bool rehab) async {
    final String system = await _buildSystemPrompt(rehab: rehab, media: media);
    final Map<String, dynamic> userTurn = <String, dynamic>{
      'role': 'user',
      'parts': <Map<String, dynamic>>[
        <String, dynamic>{'text': text},
      ],
      if (images.isNotEmpty) 'images': images,
    };
    final List<Map<String, dynamic>> contents = <Map<String, dynamic>>[..._history, userTurn];
    final String reply = cleanAiKeepCode(
      await geminiGenerate(
        systemInstruction: system,
        contents: contents,
        timeout: Duration(seconds: images.isEmpty ? 40 : 75),
      ),
    );
    if (reply.isEmpty) throw GeminiException('The AI returned an empty answer.');
    // Only the newest image turn keeps its pictures (keeps requests small, follow-ups still work).
    if (images.isNotEmpty) {
      for (final Map<String, dynamic> t in _history) {
        t.remove('images');
      }
    }
    _history
      ..add(userTurn)
      ..add(<String, dynamic>{
        'role': 'model',
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': reply},
        ],
      });
    while (_history.length > 20) {
      _history.removeRange(0, 2);
    }
    return reply;
  }

  Future<void> _send(String raw, {ChatRetry? retry}) async {
    if (_typing || _preparing) return;
    final String typed = sanitizeInput(retry?.text ?? raw, maxLen: kMaxChatLen, keepNewlines: true);
    final ChatAttachment? media = retry == null ? (_attachments.isEmpty ? null : _attachments.first) : null;
    final List<String> images = retry != null
        ? retry.images
        : <String>[for (final ChatAttachment a in _attachments) ...a.frames];
    final List<Uint8List> imageBytes = retry != null
        ? retry.imageBytes
        : <Uint8List>[for (final ChatAttachment a in _attachments) ...a.bytes];
    final String? note = retry != null
        ? retry.note
        : (media != null && media.isVideo
            ? trG('Frame-based analysis: ${media.frames.length} frames from a ${media.seconds?.round() ?? '?'} s video — not the whole video.',
                'تحليل مبني على لقطات: ${media.frames.length} لقطات من فيديو مدته ${media.seconds?.round() ?? '?'} ث — وليس الفيديو كاملاً.')
            : null);
    if (typed.isEmpty && images.isEmpty) return;
    // Rate limit: at least 2.5 s between AI calls (local emergency guidance is never blocked).
    if (emergencyReply(typed) == null) {
      if (DateTime.now().difference(_lastAiCallAt) < kAiCooldown) {
        showTbSnack(context, trG('Please wait a moment before sending another message.', 'يرجى الانتظار لحظة قبل إرسال رسالة أخرى.'),
            color: kAmber, icon: Icons.timer_outlined);
        return;
      }
      _lastAiCallAt = DateTime.now();
    }
    final String text = typed.isEmpty
        ? (media != null && media.isVideo
            ? 'Describe what is visible in these frames.'
            : 'Describe this image and anything notable in it.')
        : typed;

    setState(() {
      if (retry == null) {
        _messages.add(ChatMessage(text: typed, fromUser: true, time: DateTime.now(), imageBytes: imageBytes, note: note));
        _attachments.clear();
      }
      _typing = true;
      _progress = images.isEmpty ? '' : trG('Uploading and analysing…', 'جارٍ الرفع والتحليل…');
    });
    _controller.clear();
    _scrollToEnd();

    // Rehab-related thread detection: keeps follow-ups ("and how many reps?") in context.
    final bool rehab = looksRehabRelated(text) ||
        (_rehabThread && text.split(RegExp(r'\s+')).length <= 8 && images.isEmpty);
    _rehabThread = rehab;

    ChatMessage? answer;
    final String? urgent = emergencyReply(text);
    if (urgent != null) {
      answer = ChatMessage(text: urgent, fromUser: false, time: DateTime.now());
    } else if (!geminiConfigured) {
      answer = ChatMessage(
          text: rehab && images.isEmpty
              ? rehabBotReply(text)
              : trG('The AI assistant is not configured (no API key), so only built-in rehab guidance is available.',
                  'المساعد الذكي غير مفعّل (لا يوجد مفتاح API)، لذلك يتوفر فقط الإرشاد المدمج للتأهيل.'),
          fromUser: false,
          time: DateTime.now());
    } else {
      try {
        final String reply = await _askAi(text, images, media, rehab);
        answer = ChatMessage(text: reply, fromUser: false, time: DateTime.now());
      } catch (e) {
        final String guidance = rehab && images.isEmpty ? '\n\n${trG('Built-in guidance instead:', 'إرشاد مدمج بدلاً من ذلك:')}\n${rehabBotReply(text)}' : '';
        answer = ChatMessage(
          text: '⚠️ ${trG('AI request failed', 'فشل طلب الذكاء الاصطناعي')}: ${friendlyError(e, where: 'chat AI')}$guidance',
          fromUser: false,
          time: DateTime.now(),
          retry: ChatRetry(text: typed.isEmpty ? text : typed, images: images, imageBytes: imageBytes, note: note),
        );
      }
    }
    if (!mounted) return;
    setState(() {
      // A retried failure replaces the old error bubble.
      if (retry != null) {
        _messages.removeWhere((ChatMessage m) => identical(m.retry, retry));
      }
      _messages.add(answer!);
      _typing = false;
      _progress = '';
    });
    _scrollToEnd();
  }

  Future<void> _addImages() async {
    if (_typing || _preparing) return;
    if (_attachments.any((ChatAttachment a) => a.isVideo)) {
      showTbSnack(context, trG('Remove the video first — images and video cannot be mixed.', 'احذف الفيديو أولاً — لا يمكن الجمع بين الصور والفيديو.'),
          color: kAmber, icon: Icons.info_outline);
      return;
    }
    final int room = 3 - _attachments.length;
    if (room <= 0) {
      showTbSnack(context, trG('You can attach up to 3 images per message.', 'يمكنك إرفاق 3 صور كحد أقصى في الرسالة.'),
          color: kAmber, icon: Icons.info_outline);
      return;
    }
    final List<html.File> files = await pickBrowserFiles(accept: 'image/*', multiple: true);
    if (files.isEmpty || !mounted) return;
    setState(() {
      _preparing = true;
      _progress = trG('Preparing images…', 'جارٍ تجهيز الصور…');
    });
    final List<String> problems = <String>[];
    for (final html.File f in files.take(room)) {
      try {
        if (!f.type.startsWith('image/')) throw trG('not an image', 'ليس صورة');
        if (f.size > 25 * 1024 * 1024) throw trG('larger than 25 MB', 'أكبر من 25 ميغابايت');
        final String url = await imageFileToDataUrl(f);
        if (!mounted) return;
        setState(() => _attachments.add(ChatAttachment(name: f.name, isVideo: false, frames: <String>[url])));
      } catch (e) {
        problems.add('${sanitizeInput(f.name, maxLen: 60)}: ${e is String ? e : friendlyError(e, where: 'image attach')}');
      }
    }
    if (files.length > room) problems.add(trG('Only the first $room image(s) were added (limit 3).', 'تمت إضافة أول $room صورة فقط (الحد 3).'));
    if (!mounted) return;
    setState(() {
      _preparing = false;
      _progress = '';
    });
    if (problems.isNotEmpty) showTbSnack(context, problems.join('\n'), color: kRed, icon: Icons.error_outline);
  }

  Future<void> _addVideo() async {
    if (_typing || _preparing) return;
    if (_attachments.isNotEmpty) {
      showTbSnack(context, trG('Remove the current attachment first — one video per message, not mixed with images.', 'احذف المرفق الحالي أولاً — فيديو واحد في الرسالة ولا يُجمع مع الصور.'),
          color: kAmber, icon: Icons.info_outline);
      return;
    }
    final List<html.File> files = await pickBrowserFiles(accept: 'video/*');
    if (files.isEmpty || !mounted) return;
    final html.File f = files.first;
    setState(() {
      _preparing = true;
      _progress = trG('Reading video frames…', 'جارٍ قراءة لقطات الفيديو…');
    });
    try {
      if (!f.type.startsWith('video/')) throw trG('This is not a video file.', 'هذا ليس ملف فيديو.');
      if (f.size > 500 * 1024 * 1024) throw trG('Video is larger than 500 MB.', 'الفيديو أكبر من 500 ميغابايت.');
      final VideoFrames vf = await videoFileToFrames(f);
      if (!mounted) return;
      setState(() => _attachments.add(ChatAttachment(name: f.name, isVideo: true, frames: vf.frames, seconds: vf.seconds)));
    } catch (e) {
      if (mounted) showTbSnack(context, '${trG('Video could not be read', 'تعذرت قراءة الفيديو')}: ${e is String ? e : friendlyError(e, where: 'video attach')}', color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) {
        setState(() {
          _preparing = false;
          _progress = '';
        });
      }
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool busy = _typing || _preparing;
    final bool mobile = isMobileWidth(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Padding(
          padding: EdgeInsets.all(pagePadFor(context)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: <Color>[kNavy, kBlue]),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: Colors.white,
                      child: Icon(Icons.smart_toy, color: kNavy, size: tbIcon(context, 26)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(tx('AI Rehab Assistant'),
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
                          Text(
                            geminiConfigured
                                ? tx('Powered by Groq · GPT-OSS 20B · not a substitute for your clinician')
                                : tx('Offline guidance mode · add a Groq API key to enable AI answers'),
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: kPanelBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: kBorder),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(color: Color(0x1A0B3D91), blurRadius: 18, offset: Offset(0, 6)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(16),
                      itemCount: _messages.length + (busy ? 1 : 0),
                      itemBuilder: (BuildContext context, int i) {
                        if (i >= _messages.length) return _typingBubble(context);
                        return _bubble(context, _messages[i]);
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final String faq in kFaqs)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const Icon(Icons.bolt, size: 16, color: Color(0xFFFFD54F)),
                          label: Text(tx(faq)),
                          onPressed: () => _send(tx(faq)),
                          backgroundColor: Colors.black,
                          labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                        ),
                      ),
                  ],
                ),
              ),
              if (_attachments.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                _attachmentStrip(context),
              ],
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  IconButton(
                    tooltip: trG('Attach images (up to 3)', 'إرفاق صور (حتى 3)'),
                    onPressed: busy ? null : _addImages,
                    icon: const Icon(Icons.image_outlined, color: kPrimary),
                  ),
                  IconButton(
                    tooltip: trG('Attach a video (frame-based analysis)', 'إرفاق فيديو (تحليل بالمقاطع)'),
                    onPressed: busy ? null : _addVideo,
                    icon: const Icon(Icons.videocam_outlined, color: kPrimary),
                  ),
                  Expanded(
                    // Rebuilds on every keystroke so the text direction / alignment follows the typed language.
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (BuildContext context, TextEditingValue value, Widget? _) => TextField(
                      controller: _controller,
                      maxLength: kMaxChatLen,
                      buildCounter: noCounter,
                      onSubmitted: _send,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      style: TextStyle(color: kInk),
                      textDirection: textDirFor(value.text),
                      textAlign: TextAlign.start,
                      decoration: InputDecoration(
                        hintText: trG('Ask anything — rehab, science, code, writing…', 'اسأل عن أي شيء — تأهيل، علوم، برمجة، كتابة…'),
                        hintStyle: TextStyle(color: kMuted),
                        filled: true,
                        fillColor: kPanelBg,
                        prefixIcon: const Icon(Icons.chat_outlined, color: kPrimary),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: kBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: kBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: kPrimary, width: 2),
                        ),
                      ),
                    ),
                    ),
                  ),
                  SizedBox(width: mobile ? 6 : 10),
                  if (mobile)
                    IconButton.filled(
                      tooltip: tx('Send'),
                      onPressed: busy ? null : () => _send(_controller.text),
                      icon: const Icon(Icons.send),
                    )
                  else
                    FilledButton.icon(
                      onPressed: busy ? null : () => _send(_controller.text),
                      icon: const Icon(Icons.send),
                      label: Text(tx('Send')),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentStrip(BuildContext context) {
    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          for (int i = 0; i < _attachments.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(_attachments[i].bytes[_attachments[i].bytes.length ~/ 2],
                        width: 84, height: 84, fit: BoxFit.cover),
                  ),
                  if (_attachments[i].isVideo)
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                            trG('${_attachments[i].frames.length} frames · ${_attachments[i].seconds?.round() ?? '?'}s',
                                '${_attachments[i].frames.length} لقطات · ${_attachments[i].seconds?.round() ?? '?'}ث'),
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  Positioned(
                    top: -6,
                    right: -6,
                    child: InkWell(
                      onTap: () => setState(() => _attachments.removeAt(i)),
                      child: const CircleAvatar(radius: 11, backgroundColor: kRed, child: Icon(Icons.close, size: 14, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Message text with fenced code blocks rendered in a monospace box; direction follows the language.
  Widget _messageBody(String text, bool me) {
    final List<String> parts = text.split('```');
    final Color color = me ? Colors.white : kInk;
    final List<Widget> out = <Widget>[];
    for (int i = 0; i < parts.length; i++) {
      String chunk = parts[i];
      if (i.isOdd) {
        final int nl = chunk.indexOf('\n');
        if (nl >= 0 && nl < 20 && !chunk.substring(0, nl).contains(' ')) chunk = chunk.substring(nl + 1);
        out.add(Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(10)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(chunk.trimRight(),
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontFamily: 'monospace', color: Color(0xFFE2E8F0), fontSize: 13, height: 1.4)),
          ),
        ));
      } else if (chunk.trim().isNotEmpty) {
        out.add(Align(
          alignment: textDirFor(chunk) == TextDirection.rtl ? Alignment.centerRight : Alignment.centerLeft,
          child: SelectableText(chunk.trim(),
              textDirection: textDirFor(chunk), style: TextStyle(color: color, fontSize: 14.5, height: 1.5)),
        ));
      }
    }
    if (out.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  Widget _bubble(BuildContext context, ChatMessage m) {
    final bool me = m.fromUser;
    final String initial = ProfileScope.read(context).name.trim().isEmpty
        ? tx('U')
        : ProfileScope.read(context).name.trim()[0].toUpperCase();
    final bool failed = m.retry != null;
    final Color bg = me ? kPrimary : ((m.urgent || failed) ? kSoftRed : kIce);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          if (!me) ...<Widget>[
            CircleAvatar(
              radius: 16,
              backgroundColor: (m.urgent || failed) ? kRed : kPrimary,
              child: Icon(Icons.smart_toy, color: Colors.white, size: tbIcon(context, 18)),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: bg,
                  border: (m.urgent || failed) ? Border.all(color: kRed, width: 1.5) : null,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(me ? 18 : 4),
                    bottomRight: Radius.circular(me ? 4 : 18),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (m.imageBytes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final Uint8List b in m.imageBytes)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(b, width: 110, height: 110, fit: BoxFit.cover),
                              ),
                          ],
                        ),
                      ),
                    if (m.note != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(m.note!, style: TextStyle(color: me ? Colors.white70 : kMuted, fontSize: 11.5, fontStyle: FontStyle.italic)),
                      ),
                    _messageBody(m.text, me),
                    if (failed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton.icon(
                          onPressed: (_typing || _preparing) ? null : () => _send('', retry: m.retry),
                          icon: const Icon(Icons.refresh, size: 18),
                          label: Text(trG('Retry', 'إعادة المحاولة')),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(fmtTime(m.time), style: TextStyle(color: me ? Colors.white70 : kMuted, fontSize: 10.5)),
                  ],
                ),
              ),
            ),
          ),
          if (me) ...<Widget>[
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.black,
              child: Text(initial, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _typingBubble(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 16,
            backgroundColor: kPrimary,
            child: Icon(Icons.smart_toy, color: Colors.white, size: tbIcon(context, 18)),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: kIce, borderRadius: BorderRadius.circular(18)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: kPrimary)),
                const SizedBox(width: 10),
                Text(_progress.isEmpty ? tx('TherapyBuddy is typing…') : _progress,
                    style: TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}