// =============================================================================
// TherapyBuddy — doctor_dashboard.dart
// Therapist portal: TrendChartPainter, DoctorDashboard (+ admin approval card) and RehabPlanPanel.
// (Verbatim split of the original single-file lib/main.dart.)
// =============================================================================

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import 'app_core.dart';
import 'app_services.dart';
import 'main.dart';
import 'patient_screens.dart';

// =============================================================================
// DOCTOR DASHBOARD — CLINICIAN VIEW (real-time Firestore, Gemini summary, PDF)
// =============================================================================

class TrendChartPainter extends CustomPainter {
  TrendChartPainter({required this.rom, required this.pain, required this.labels});

  final List<double> rom;
  final List<int> pain;
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    const double left = 44;
    const double right = 32;
    const double top = 14;
    const double bottom = 30;
    final Rect plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    if (plot.width <= 0 || plot.height <= 0) return;

    final Paint grid = Paint()
      ..color = const Color(0xFFE2EAF5)
      ..strokeWidth = 1;
    for (int v = 0; v <= 120; v += 30) {
      final double y = plot.bottom - plot.height * v / 120;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      paintLabel(canvas, '$v%', Offset(plot.left - 6, y),
          const TextStyle(color: kPrimary, fontSize: 10, fontWeight: FontWeight.w700),
          align: TextAlign.right);
    }
    for (int v = 0; v <= 10; v += 5) {
      final double y = plot.bottom - plot.height * v / 10;
      paintLabel(canvas, '$v', Offset(plot.right + 8, y),
          const TextStyle(color: kOrange, fontSize: 10, fontWeight: FontWeight.w700),
          align: TextAlign.left);
    }

    final double targetY = plot.bottom - plot.height * 100 / 120;
    drawDashedLine(canvas, Offset(plot.left, targetY), Offset(plot.right, targetY),
        Paint()
          ..color = kGreen
          ..strokeWidth = 1.5);
    paintLabel(canvas, 'Target ROM', Offset(plot.left + 6, targetY - 9),
        const TextStyle(color: kGreen, fontSize: 10, fontWeight: FontWeight.w800),
        align: TextAlign.left);

    if (rom.isEmpty) return;
    final int n = rom.length;
    double xAt(int i) => n == 1 ? plot.center.dx : plot.left + plot.width * i / (n - 1);
    double romY(double v) => plot.bottom - plot.height * clampD(v, 0, 120) / 120;
    double painY(int v) => plot.bottom - plot.height * v / 10;

    final Path romLine = Path();
    final Path area = Path();
    for (int i = 0; i < n; i++) {
      final Offset p = Offset(xAt(i), romY(rom[i]));
      if (i == 0) {
        romLine.moveTo(p.dx, p.dy);
        area.moveTo(p.dx, plot.bottom);
        area.lineTo(p.dx, p.dy);
      } else {
        romLine.lineTo(p.dx, p.dy);
        area.lineTo(p.dx, p.dy);
      }
    }
    area.lineTo(xAt(n - 1), plot.bottom);
    area.close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x551E88E5), Color(0x051E88E5)],
        ).createShader(plot),
    );
    canvas.drawPath(
      romLine,
      Paint()
        ..color = kPrimary
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );

    final Path painLine = Path();
    for (int i = 0; i < n; i++) {
      final Offset p = Offset(xAt(i), painY(pain[i]));
      if (i == 0) {
        painLine.moveTo(p.dx, p.dy);
      } else {
        painLine.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      painLine,
      Paint()
        ..color = kOrange
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );

    for (int i = 0; i < n; i++) {
      final Offset rp = Offset(xAt(i), romY(rom[i]));
      canvas.drawCircle(rp, 5, Paint()..color = Colors.white);
      canvas.drawCircle(
        rp,
        5,
        Paint()
          ..color = kPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      final Offset pp = Offset(xAt(i), painY(pain[i]));
      if (pain[i] >= 8) {
        canvas.drawCircle(pp, 10, Paint()..color = const Color(0x40DC2626));
        canvas.drawCircle(pp, 6, Paint()..color = kRed);
      } else {
        canvas.drawCircle(pp, 4.5, Paint()..color = kOrange);
      }
      paintLabel(canvas, labels[i], Offset(xAt(i), plot.bottom + 15),
          TextStyle(color: kMuted, fontSize: 10, fontWeight: FontWeight.w600));
    }
  }

  @override
  bool shouldRepaint(covariant TrendChartPainter oldDelegate) => true;
}


// ----------------------------------------------------------------- dashboard

class DoctorDashboard extends StatefulWidget {
  const DoctorDashboard({super.key});

  @override
  State<DoctorDashboard> createState() => _DoctorDashboardState();
}

class _DoctorDashboardState extends State<DoctorDashboard> {
  String? _selected;
  String? _summary;
  bool _generating = false;
  bool _exporting = false;
  bool _seeding = false;
  bool _criticalOnly = false;

  // Created once: Firestore listeners stay attached across rebuilds.
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _patientsStream = Repo.allPatients().snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _sessionsStream = Repo.allSessions().snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _alertsStream = Repo.allAlerts().snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _apptStream = Repo.allUpcomingAppointments().snapshots();

  Patient? _resolve(List<Patient> patients) {
    if (patients.isEmpty) return null;
    for (final Patient p in patients) {
      if (p.id == _selected) return p;
    }
    return patients.first;
  }

  Future<void> _generate(Patient p, List<SessionLog> all) async {
    final UserProfile me = ProfileScope.read(context);
    setState(() {
      _generating = true;
      _summary = null;
    });
    final List<PromEntry> proms = await Repo.recentProms(p.id);
    final String text = await generateAiSummary(p, all, proms: proms);
    if (!mounted) return;
    setState(() {
      _summary = text;
      _generating = false;
    });
    // Persist the note so the clinical history survives reloads and is visible live.
    try {
      await Repo.saveClinicalNote(patientId: p.id, summary: text, therapistName: me.name);
    } catch (e) {
      if (mounted) {
        showTbSnack(context, txf('Summary generated but could not be saved: {0}', <Object?>[friendlyError(e, where: 'clinicalNote')]), color: kRed, icon: Icons.cloud_off);
      }
    }
  }

  Future<void> _seedDemo(Patient p) async {
    setState(() => _seeding = true);
    try {
      await Repo.seedDemoHistory(p);
      if (mounted) {
        showTbSnack(context, txf('Seeded 6 demo sessions for {0}.', <Object?>[p.name]), color: kGreen, icon: Icons.auto_graph);
      }
    } catch (e) {
      if (mounted) showTbSnack(context, txf('Could not seed demo history: {0}', <Object?>[friendlyError(e, where: 'seed')]), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _exportPdf(Patient p, List<SessionLog> all, UserProfile me) async {
    setState(() => _exporting = true);
    try {
      final List<PromEntry> proms = await Repo.recentProms(p.id);
      final String assessment = _summary ?? buildClinicalSummary(p, all, proms: proms);
      final Uint8List bytes = await buildMedicalReportPdf(
        patient: p,
        sessionsAsc: all,
        assessment: assessment,
        therapistName: me.name,
        proms: proms,
      );
      final String safeName = p.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      await Printing.sharePdf(bytes: bytes, filename: 'TherapyBuddy_Report_${safeName}_${dateKey(DateTime.now())}.pdf');
      if (mounted) {
        showTbSnack(context, txf('Medical report for {0} is ready (PDF).', <Object?>[p.name]), color: kGreen, icon: Icons.picture_as_pdf);
      }
    } catch (e) {
      if (mounted) showTbSnack(context, txf('Could not create the PDF: {0}', <Object?>[friendlyError(e, where: 'pdf')]), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile me = ProfileScope.of(context);
    return streamList<Patient>(
      stream: _patientsStream,
      map: Patient.fromDoc,
      builder: (BuildContext c1, List<Patient> patients) => streamList<SessionLog>(
        stream: _sessionsStream,
        map: SessionLog.fromDoc,
        builder: (BuildContext c2, List<SessionLog> sessions) => streamList<PainAlert>(
          stream: _alertsStream,
          map: PainAlert.fromDoc,
          builder: (BuildContext c3, List<PainAlert> alerts) => streamList<Appointment>(
            stream: _apptStream,
            map: Appointment.fromDoc,
            builder: (BuildContext c4, List<Appointment> appts) => _content(c4, me, patients, sessions, alerts, appts),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, UserProfile me, List<Patient> patients, List<SessionLog> sessions,
      List<PainAlert> alerts, List<Appointment> appts) {
    final DateTime now = DateTime.now();
    final bool wide = MediaQuery.sizeOf(context).width >= 1150;

    final List<SessionLog> week = sessions.where((s) => now.difference(s.time).inDays < 7).toList();
    final double avgPain = week.isEmpty ? 0 : week.fold<int>(0, (int a, SessionLog s) => a + s.pain) / week.length;
    final double avgRom =
        week.isEmpty ? 0 : week.fold<double>(0, (double a, SessionLog s) => a + s.romPercent) / week.length;
    final List<Appointment> upcoming = upcomingOf(appts);
    final List<PainAlert> open = openAlertsOf(alerts);
    final int criticalCount = sessions.where((s) => s.isCritical).length;

    final Widget trend = _trendPanel(context, me, patients, sessions);
    final Widget schedule = _appointmentsPanel(context, upcoming);
    final Widget cohort = _cohortPanel(context, patients, sessions);

    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (me.isAdmin) ...<Widget>[AdminInvitesCard(me: me), kGap],
          _header(context, me, open.length, now),
          if (open.isNotEmpty) ...<Widget>[kGap, _alertsBanner(context, me, open)],
          kGap,
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: <Widget>[
              KpiCard(icon: Icons.groups, label: tx('Active patients'), value: '${patients.length}'),
              KpiCard(icon: Icons.event_repeat, label: tx('Sessions (7 days)'), value: '${week.length}', color: kBlue),
              KpiCard(
                icon: Icons.warning_amber_rounded,
                label: tx('Critical red flags'),
                value: '$criticalCount',
                caption: txf('{0} unacknowledged', <Object?>[open.length]),
                color: kRed,
                highlight: open.isNotEmpty,
              ),
              KpiCard(icon: Icons.sentiment_dissatisfied, label: tx('Avg pain (7 days)'), value: avgPain.toStringAsFixed(1), color: kOrange),
              KpiCard(icon: Icons.straighten, label: tx('Avg ROM (7 days)'), value: '${avgRom.round()}%', color: kGreen),
              KpiCard(icon: Icons.calendar_month, label: tx('Upcoming appointments'), value: '${upcoming.length}', color: kViolet),
            ],
          ),
          kGap,
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 7, child: trend),
                const SizedBox(width: 20),
                Expanded(flex: 5, child: Column(children: <Widget>[schedule, kGap, cohort])),
              ],
            )
          else ...<Widget>[trend, kGap, schedule, kGap, cohort],
          if (_resolve(patients) != null) ...<Widget>[
            kGap,
            RehabPlanPanel(
              key: ValueKey<String>('plan_${_resolve(patients)!.id}'),
              patient: _resolve(patients)!,
              therapistName: me.name,
            ),
          ],
          kGap,
          _sessionLogPanel(context, sessions, criticalCount),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, UserProfile me, int openAlerts, DateTime now) {
    final String initials = me.name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join().toUpperCase();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: <Color>[kNavy, kPrimary, Color(0xFF26A0DA)]),
        borderRadius: BorderRadius.circular(22),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x330B3D91), blurRadius: 24, offset: Offset(0, 10)),
        ],
      ),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 28,
            backgroundColor: Colors.white,
            child: Text(initials.isEmpty ? tx('DR') : initials,
                style: const TextStyle(color: kNavy, fontWeight: FontWeight.w900, fontSize: 18)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(me.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
                Text(txf('Clinician Dashboard · live sync · {0}', <Object?>[fmtDay(now)]),
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: openAlerts > 0 ? kRed : const Color(0x33FFFFFF),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Text(
              openAlerts > 0 ? txf('🚨 {0} open alert{1}', <Object?>[openAlerts, openAlerts == 1 ? '' : 's']) : tx('✔ No open alerts'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _alertsBanner(BuildContext context, UserProfile me, List<PainAlert> open) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSoftRed,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kRed, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.notification_important, color: kRed, size: tbIcon(context, 24)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(txf('Urgent Red-Flag Alerts ({0})', <Object?>[open.length]),
                    style: const TextStyle(color: kRed, fontSize: 16, fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final PainAlert a in open.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: kRed,
                    child: Text('${a.pain}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      txf('{0} reported {1}/10 pain during {2} · ' '{3} {4}', <Object?>[a.patientName, a.pain, exNameL(a.exerciseName), relDay(a.time), fmtTime(a.time)]),
                      style: TextStyle(color: kInk, fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      try {
                        await Repo.acknowledgeAlert(a.id, me.name);
                      } catch (e) {
                        if (context.mounted) {
                          showTbSnack(context, txf('Could not acknowledge: {0}', <Object?>[friendlyError(e, where: 'ack')]), color: kRed, icon: Icons.cloud_off);
                        }
                      }
                    },
                    child: Text(tx('Acknowledge')),
                  ),
                ],
              ),
            ),
          if (open.length > 5)
            Text(txf('+ {0} more open alerts', <Object?>[open.length - 5]),
                style: const TextStyle(color: kRed, fontWeight: FontWeight.w700, fontSize: 12.5)),
        ],
      ),
    );
  }

  Widget _trendPanel(BuildContext context, UserProfile me, List<Patient> patients, List<SessionLog> sessions) {
    final Patient? p = _resolve(patients);
    if (p == null) {
      return Panel(
        title: tx('Recovery Progress Charts'),
        icon: Icons.insights,
        child: Text(tx('No patients have registered yet. Patients appear here as soon as they create an account.'),
            style: TextStyle(color: kMuted)),
      );
    }
    final List<SessionLog> all = sessionsOf(sessions, p.id);
    final List<SessionLog> recent = all.length > 8 ? all.sublist(all.length - 8) : all;

    return Panel(
      title: tx('Recovery Progress Charts'),
      icon: Icons.insights,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final Patient pt in patients)
                choicePill(
                  label: pt.name,
                  selected: pt.id == p.id,
                  onTap: () => setState(() {
                    _selected = pt.id;
                    _summary = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(txf('{0} · {1} · {2} session{3} · 🔥 {4}-day streak', <Object?>[p.name, p.email, all.length, all.length == 1 ? '' : 's', p.effectiveStreak]),
              style: TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 12),
          SizedBox(
            height: 250,
            child: recent.isEmpty
                ? Center(child: Text(tx('No sessions recorded yet.'), style: TextStyle(color: kMuted)))
                : Tooltip(
                    message: _trendTip(recent),
                    child: CustomPaint(
                    painter: TrendChartPainter(
                      rom: recent.map((SessionLog e) => e.romPercent).toList(),
                      pain: recent.map((SessionLog e) => e.pain).toList(),
                      labels: recent.map((SessionLog e) => '${e.time.day}/${e.time.month}').toList(),
                    ),
                  )),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: <Widget>[
              LegendDot(color: kPrimary, label: tx('ROM (% of target angle, left axis)')),
              LegendDot(color: kOrange, label: tx('Pain score 0–10 (right axis)')),
              LegendDot(color: kRed, label: tx('Red flag (pain ≥ 8)')),
              LegendDot(color: kGreen, label: tx('Target ROM')),
            ],
          ),
          _outcomesBlock(context, p, all),
          const SizedBox(height: 18),
          Divider(color: kBorder),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome, color: kViolet, size: tbIcon(context, 22)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tx('AI Clinical Summary'), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: kInk)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              FilledButton.icon(
                onPressed: _generating ? null : () => _generate(p, all),
                icon: _generating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Icon(Icons.auto_awesome),
                label: Text(_generating ? tx('Analyzing sessions…') : tx('Generate AI Clinical Summary')),
              ),
              FilledButton.icon(
                onPressed: _exporting ? null : () => _exportPdf(p, all, me),
                icon: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Icon(Icons.picture_as_pdf),
                label: Text(_exporting ? tx('Building PDF…') : tx('Export Medical Report (PDF)')),
              ),
              if (me.isAdmin) // demo data is an admin-only tool (firestore.rules enforces it too)
                FilledButton.icon(
                  onPressed: _seeding ? null : () => _seedDemo(p),
                  icon: _seeding
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                        )
                      : const Icon(Icons.auto_graph),
                  label: Text(_seeding ? tx('Seeding…') : tx('Seed Demo History')),
                ),
            ],
          ),
          if (_summary != null) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kViolet.withAlpha(150)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final String line in _summary!.split('\n').where((String l) => l.trim().isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SelectableText(line, style: TextStyle(color: kInk, fontSize: 14, height: 1.45)),
                    ),
                  Text(
                    tx('Automated draft generated from logged session data — clinician review required before acting.'),
                    style: TextStyle(color: kMuted, fontSize: 11, fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          _clinicalNotesHistory(context, p),
        ],
      ),
    );
  }

  /// Tooltip text for the trend chart: latest session numbers + painful-arc angles.
  String _trendTip(List<SessionLog> recent) {
    if (recent.isEmpty) return '';
    final SessionLog l = recent.last;
    final String arc = l.painAngles.isEmpty
        ? ''
        : '\n${trG('Pain reported at', 'الألم عند')}: ${painAnglesText(l.painAngles)}';
    return '${exNameL(l.exerciseName)} · ROM ${l.romPercent.round()}% · ${trG('Pain', 'الألم')} ${l.pain}/10$arc';
  }

  /// Limb symmetry pills, painful-arc summary and the PROM trend for the selected patient (nothing when empty).
  Widget _outcomesBlock(BuildContext context, Patient p, List<SessionLog> all) {
    final Map<String, double> lsi = lsiByExercise(p.healthyBaselines, all);
    final List<SessionLog> arcs = all.reversed.where((SessionLog s) => s.painAngles.isNotEmpty).take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (lsi.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: <Widget>[for (final MapEntry<String, double> e in lsi.entries) lsiPill(e.key, e.value)]),
        ],
        if (arcs.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(trG('Painful arc (angles where pain was reported)', 'القوس المؤلم (زوايا الإبلاغ عن الألم)'),
              style: TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 13.5)),
          const SizedBox(height: 4),
          for (final SessionLog s in arcs)
            Text('${s.time.day}/${s.time.month} · ${exNameL(s.exerciseName)}: ${painAnglesText(s.painAngles)}',
                style: TextStyle(color: kRed, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ],
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          key: ValueKey<String>('proms_${p.id}'),
          stream: Repo.promsStream(p.id),
          builder: (BuildContext c, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
            if (!snap.hasData || snap.data!.docs.isEmpty) return const SizedBox.shrink();
            final List<PromEntry> list = sortedProms(snap.data!.docs.map(PromEntry.fromDoc).toList());
            final PromEntry last = list.first;
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(trG('Functional check-in (PROM)', 'التقييم الوظيفي (PROM)'),
                      style: TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 13.5)),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      TagChip(text: '${last.score.round()}% · ${last.instrument}', color: kPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                              value: clampD(last.score / 100, 0, 1), minHeight: 10, backgroundColor: kIce, color: kPrimary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                      '${trG('History', 'السجل')}: ${list.take(8).toList().reversed.map((PromEntry e) => '${e.score.round()}%').join(' → ')} · ${fmtDay(last.time)}',
                      style: TextStyle(color: kMuted, fontSize: 12)),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  /// Real-time history of saved AI clinical notes: users/{patientId}/clinicalNotes.
  Widget _clinicalNotesHistory(BuildContext context, Patient p) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      key: ValueKey<String>('notes_${p.id}'),
      stream: Repo.clinicalNotesStream(p.id),
      builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
        final List<Widget> kids = <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.history_edu, color: kNavy, size: tbIcon(context, 20)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tx('Saved Clinical Notes'),
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: kInk)),
              ),
              if (snap.hasData) TagChip(text: '${snap.data!.docs.length}', color: kViolet),
            ],
          ),
          const SizedBox(height: 8),
        ];
        if (snap.hasError) {
          kids.add(Text(txf('Could not load notes: {0}', <Object?>[friendlyError(snap.error, where: 'notes')]), style: const TextStyle(color: kRed, fontSize: 12.5)));
        } else if (!snap.hasData) {
          kids.add(const Center(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: kPrimary)),
            ),
          ));
        } else if (snap.data!.docs.isEmpty) {
          kids.add(Text(tx('No saved notes yet — generate an AI Clinical Summary and it is stored here automatically.'),
              style: TextStyle(color: kMuted, fontSize: 12.5)));
        } else {
          for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.data!.docs) {
            final Map<String, dynamic> m = d.data();
            final DateTime? ts = (m['timestamp'] as Timestamp?)?.toDate();
            final String summary = (m['summary'] as String?) ?? '';
            final String by = (m['therapistName'] as String?) ?? 'Therapist';
            kids.add(Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('${ts == null ? tx('Saving…') : fmtDateTime(ts)} · $by',
                      style: TextStyle(color: kMuted, fontSize: 11.5, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  for (final String line in summary.split('\n').where((String l) => l.trim().isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SelectableText(line, style: TextStyle(color: kInk, fontSize: 13, height: 1.4)),
                    ),
                ],
              ),
            ));
          }
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids);
      },
    );
  }

  Widget _appointmentsPanel(BuildContext context, List<Appointment> upcoming) {
    return Panel(
      title: tx('Appointment Schedule'),
      icon: Icons.calendar_month,
      trailing: TagChip(text: txf('{0} upcoming', <Object?>[upcoming.length]), color: kPrimary),
      child: upcoming.isEmpty
          ? Text(tx('No upcoming appointments.'), style: TextStyle(color: kMuted))
          : Column(
              children: <Widget>[
                for (final Appointment a in upcoming.take(8))
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: a.confirmed ? kSoft : kSoftAmber,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: a.confirmed ? kBorder : const Color(0xFFF5B942)),
                    ),
                    child: Row(
                      children: <Widget>[
                        Container(
                          constraints: const BoxConstraints(minWidth: 64),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(color: kNavy, borderRadius: BorderRadius.circular(12)),
                          child: Column(
                            children: <Widget>[
                              Text(kWd[a.date.weekday - 1],
                                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
                              Text('${a.date.day}',
                                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                              Text(a.slot, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(a.patientName, style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
                              Text('${tx(a.type)} · ${relDay(a.date)}', style: TextStyle(color: kMuted, fontSize: 12.5)),
                              Text(
                                a.confirmed ? tx('✔ Confirmed') : tx('⏳ Pending confirmation'),
                                style: TextStyle(
                                  color: a.confirmed ? kGreen : kAmberText,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!a.confirmed) ...<Widget>[
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () async {
                              try {
                                await Repo.confirmAppointment(a.id);
                              } catch (e) {
                                if (context.mounted) {
                                  showTbSnack(context, txf('Could not confirm: {0}', <Object?>[friendlyError(e, where: 'confirm')]), color: kRed, icon: Icons.cloud_off);
                                }
                              }
                            },
                            child: Text(tx('Confirm')),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _cohortPanel(BuildContext context, List<Patient> patients, List<SessionLog> sessions) {
    return Panel(
      title: tx('Cohort Comparison'),
      icon: Icons.compare_arrows,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(tx('Range-of-motion gain vs. pain reduction since each patient\'s first logged session'),
              style: TextStyle(color: kMuted, fontSize: 12.5)),
          const SizedBox(height: 14),
          if (patients.isEmpty) Text(tx('No patients yet.'), style: TextStyle(color: kMuted)),
          for (final Patient p in patients) _cohortRow(context, p, sessionsOf(sessions, p.id)),
        ],
      ),
    );
  }

  Widget _cohortRow(BuildContext context, Patient p, List<SessionLog> s) {
    if (s.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 13,
              backgroundColor: p.color,
              child: Text(p.initials, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(p.name, style: TextStyle(fontWeight: FontWeight.w800, color: kInk))),
            Text(tx('No sessions yet'), style: TextStyle(color: kMuted, fontSize: 12)),
          ],
        ),
      );
    }
    final double romGain = s.last.romPercent - s.first.romPercent;
    final int painDrop = s.first.pain - s.last.pain;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 13,
                backgroundColor: p.color,
                child: Text(p.initials, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(p.name, style: TextStyle(fontWeight: FontWeight.w800, color: kInk))),
              if (s.last.isCritical) TagChip(text: tx('RED FLAG'), color: kRed),
            ],
          ),
          const SizedBox(height: 6),
          _bar(
            label: txf('ROM {0}{1} pts', <Object?>[romGain >= 0 ? '+' : '', romGain.round()]),
            fraction: clampD(romGain.abs() / 40, 0.03, 1),
            color: romGain >= 0 ? kPrimary : kRed,
          ),
          const SizedBox(height: 4),
          _bar(
            label: painDrop > 0 ? txf('Pain −{0}', <Object?>[painDrop]) : (painDrop == 0 ? tx('Pain ±0') : txf('Pain +{0}', <Object?>[-painDrop])),
            fraction: clampD(painDrop.abs() / 6, 0.03, 1),
            color: painDrop > 0 ? kGreen : (painDrop == 0 ? kMuted : kRed),
          ),
        ],
      ),
    );
  }

  Widget _bar({required String label, required double fraction, required Color color}) {
    return Row(
      children: <Widget>[
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Stack(
              children: <Widget>[
                Container(height: 12, color: kIce),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fraction,
                  child: Container(height: 12, color: color),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 104,
          child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
        ),
      ],
    );
  }

  Widget _sessionLogPanel(BuildContext context, List<SessionLog> sessions, int criticalCount) {
    final List<SessionLog> all = <SessionLog>[...sessions]..sort((a, b) => b.time.compareTo(a.time));
    final List<SessionLog> shown = (_criticalOnly ? all.where((s) => s.isCritical) : all).take(30).toList();
    return Panel(
      title: tx('Patient Session Log'),
      icon: Icons.list_alt,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              choicePill(
                label: txf('All sessions ({0})', <Object?>[all.length]),
                selected: !_criticalOnly,
                onTap: () => setState(() => _criticalOnly = false),
              ),
              choicePill(
                label: txf('Critical only ({0})', <Object?>[criticalCount]),
                selected: _criticalOnly,
                onTap: () => setState(() => _criticalOnly = true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (shown.isEmpty) Text(tx('No sessions match this filter.'), style: TextStyle(color: kMuted)),
          for (final SessionLog s in shown) _logRow(context, s),
        ],
      ),
    );
  }

  Widget _logRow(BuildContext context, SessionLog s) {
    final bool critical = s.isCritical;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: critical ? kSoftRed : kSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: critical ? kRed : kBorder, width: critical ? 2 : 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: painColor(s.pain), shape: BoxShape.circle),
            child: Text('${s.pain}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(s.patientName, style: TextStyle(fontWeight: FontWeight.w900, color: kInk, fontSize: 15)),
                    if (critical)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: kRed, borderRadius: BorderRadius.circular(20)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.warning_rounded, color: Colors.white, size: 14),
                            SizedBox(width: 4),
                            Text(tx('CRITICAL RED FLAG'),
                                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.6)),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  txf('{0} · {1} reps ({2} optimal, {3}% form) · ' 'ROM {4}% · peak {5}°/{6}°', <Object?>[exNameL(s.exerciseName), s.reps, s.goodReps, s.formScore, s.romPercent.round(), s.peakAngle.round(), s.target.round()]),
                  style: TextStyle(color: kInk, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  txf('Pain {0}/10 · {1} · {2} {3}', <Object?>[s.pain, s.symptoms.join(', '), relDay(s.time), fmtTime(s.time)]),
                  style: TextStyle(
                    color: critical ? kRed : kMuted,
                    fontSize: 12.5,
                    fontWeight: critical ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (s.painAngles.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text('${trG('Pain reported at', 'الألم عند')}: ${painAnglesText(s.painAngles)}',
                      style: TextStyle(color: kRed, fontSize: 12.5, fontWeight: FontWeight.w700)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}


// =============================================================================
// THERAPIST: CUSTOM REHAB PLAN + DIRECT NOTE (writes users/{patientId})
// =============================================================================

class RehabPlanPanel extends StatefulWidget {
  const RehabPlanPanel({super.key, required this.patient, required this.therapistName});

  final Patient patient;
  final String therapistName;

  @override
  State<RehabPlanPanel> createState() => _RehabPlanPanelState();
}

class _RehabPlanPanelState extends State<RehabPlanPanel> {
  late final TextEditingController _note = TextEditingController(text: widget.patient.therapistNote);
  final Map<String, double> _target = <String, double>{};
  final Map<String, int> _reps = <String, int>{};
  final Map<String, int> _hold = <String, int>{};
  final Map<String, int> _sets = <String, int>{};
  final Map<String, int> _rest = <String, int>{};
  final Map<String, double?> _maxSafe = <String, double?>{};
  final Set<String> _dirty = <String>{}; // exercises the doctor is currently editing (never overwritten)
  final Set<String> _busy = <String>{};
  String _joint = 'All';
  bool _sendingNote = false;

  @override
  void initState() {
    super.initState();
    for (final ExerciseDef e in kExercises) {
      _load(e, widget.patient.rehabPlan[e.id]);
    }
  }

  void _load(ExerciseDef e, RehabRx? rx) {
    _target[e.id] = _snap(e, rx?.target ?? e.target);
    _reps[e.id] = clampI(rx?.reps ?? 10, 1, 50);
    _hold[e.id] = clampI(rx?.holdSeconds ?? kDefaultHoldSeconds, 0, 10);
    _sets[e.id] = clampI(rx?.sets ?? kDefaultSets, 1, 10);
    _rest[e.id] = clampI(rx?.restSeconds ?? kDefaultRestSeconds, 15, 180);
    _maxSafe[e.id] = rx?.maxSafeAngle;
  }

  /// The prescription changed in Firestore (e.g. the Adaptive Plan Engine ran): refresh every exercise
  /// the doctor is not editing right now.
  @override
  void didUpdateWidget(RehabPlanPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient.id != widget.patient.id) {
      _dirty.clear();
      for (final ExerciseDef e in kExercises) {
        _load(e, widget.patient.rehabPlan[e.id]);
      }
      return;
    }
    if (rehabPlanSignature(oldWidget.patient.rehabPlan) == rehabPlanSignature(widget.patient.rehabPlan)) return;
    for (final ExerciseDef e in kExercises) {
      if (_dirty.contains(e.id)) continue;
      _load(e, widget.patient.rehabPlan[e.id]);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  double _minT(ExerciseDef e) => e.rest > 0 ? e.rest + 10 : 10;

  double _maxT(ExerciseDef e) {
    switch (e.kind) {
      case ExerciseKind.neck:
        return 70;
      case ExerciseKind.shoulder:
        return 170;
      case ExerciseKind.knee:
        return 140;
      case ExerciseKind.elbow:
        return 150;
      case ExerciseKind.spine:
        return 180;
      case ExerciseKind.hand:
        return 180;
    }
  }

  double _snap(ExerciseDef e, double v) => (clampD(v, _minT(e), _maxT(e)) / 5).round() * 5.0;

  Future<void> _saveEx(ExerciseDef e) async {
    setState(() => _busy.add(e.id));
    try {
      final double? maxA = _maxSafe[e.id];
      await Repo.saveExercisePlan(
        widget.patient.id,
        e.id,
        _target[e.id]!,
        _reps[e.id]!,
        holdSeconds: _hold[e.id],
        maxSafeAngle: maxA == null ? null : clampD(maxA, _target[e.id]! + 5, 180),
        sets: _sets[e.id],
        restSeconds: _rest[e.id],
      );
      _dirty.remove(e.id);
      if (mounted) {
        showTbSnack(context, txf('Plan saved for {0} — applied in their AI Coach.', <Object?>[widget.patient.name]), color: kGreen);
      }
    } catch (err) {
      if (mounted) showTbSnack(context, txf('Could not save the plan: {0}', <Object?>[friendlyError(err, where: 'plan')]), color: kRed, icon: Icons.cloud_off);
    } finally {
      if (mounted) setState(() => _busy.remove(e.id));
    }
  }

  Future<void> _resetEx(ExerciseDef e) async {
    setState(() => _busy.add(e.id));
    try {
      await Repo.clearExercisePlan(widget.patient.id, e.id);
      if (mounted) {
        setState(() {
          _dirty.remove(e.id);
          _load(e, null);
        });
        showTbSnack(context, tx('Back to the library default.'), color: kNavy, icon: Icons.restart_alt);
      }
    } catch (err) {
      if (mounted) showTbSnack(context, txf('Could not reset: {0}', <Object?>[friendlyError(err, where: 'planReset')]), color: kRed, icon: Icons.cloud_off);
    } finally {
      if (mounted) setState(() => _busy.remove(e.id));
    }
  }

  Future<void> _sendNote() async {
    setState(() => _sendingNote = true);
    try {
      final String note = sanitizeInput(_note.text, maxLen: kMaxNoteLen, keepNewlines: true);
      await Repo.saveTherapistNote(widget.patient.id, note, widget.therapistName);
      if (mounted) {
        showTbSnack(context, note.isEmpty ? tx('Note cleared.') : tx('Note sent to the patient.'),
            color: kGreen, icon: Icons.send);
      }
    } catch (err) {
      if (mounted) showTbSnack(context, txf('Could not send the note: {0}', <Object?>[friendlyError(err, where: 'note')]), color: kRed, icon: Icons.cloud_off);
    } finally {
      if (mounted) setState(() => _sendingNote = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Patient p = widget.patient;
    final List<ExerciseDef> visible =
        kExercises.where((ExerciseDef e) => _joint == 'All' || e.joint == _joint).toList();
    final DateTime? at = p.therapistNoteAt;
    return Panel(
      title: tx('Custom Rehab Plan & Therapist Note'),
      icon: Icons.assignment_ind,
      trailing: TagChip(text: p.name, color: p.color),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(tx('Therapist Instruction Note'), style: TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLength: kMaxNoteLen,
            buildCounter: noCounter,
            minLines: 2,
            maxLines: 4,
            style: TextStyle(color: kInk),
            decoration: InputDecoration(
              hintText: txf('Write an instruction for {0} — it appears as a banner on their AI Coach tab.', <Object?>[p.name]),
              filled: true,
              fillColor: kPanelBg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: kBorder)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: kBorder)),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              FilledButton.icon(
                onPressed: _sendingNote ? null : _sendNote,
                icon: const Icon(Icons.send),
                label: Text(_sendingNote ? tx('Sending…') : tx('Send Note to Patient')),
              ),
              if (p.therapistNote.isNotEmpty && at != null)
                Text(txf('Last sent {0}', <Object?>[fmtDateTime(at)]), style: TextStyle(color: kMuted, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 18),
          Text(tx('Prescribed Target Angle & Reps per Set'), style: TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 4),
          Text(tx('Saved values replace the library defaults for this patient and are tagged “Prescribed by Therapist”.'),
              style: TextStyle(color: kMuted, fontSize: 12)),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final String f in kJointFilters)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: choicePill(label: f, selected: _joint == f, onTap: () => setState(() => _joint = f)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < visible.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == visible.length - 1 ? 0 : 12),
              child: _row(context, visible[i]),
            ),
        ],
      ),
    );
  }

  /// "Auto-adjusted: 10 → 8 reps (high pain)" — null when the prescription was not changed automatically.
  String? _adaptCaption(RehabRx? rx) {
    if (rx == null || !rx.isAutoAdjusted) return null;
    final bool reps = rx.adaptField == 'reps';
    String v(double x) => reps ? '${x.round()}' : '${x.round()}°';
    final String unit = reps ? tx('reps') : tx('target');
    final String why;
    switch (rx.adaptReason) {
      case 'high_pain':
        why = trG('high pain', 'ألم مرتفع');
        break;
      case 'too_hard':
        why = trG('rated too hard', 'قيّمها المريض صعبة جداً');
        break;
      case 'too_easy':
        why = trG('low pain, full range, rated too easy', 'ألم منخفض ومدى كامل وسهلة جداً');
        break;
      default:
        why = rx.adaptReason ?? '';
    }
    final DateTime? at = rx.adaptAt;
    return '${trG('Auto-adjusted', 'تعديل تلقائي')}: ${v(rx.adaptFrom!)} → ${v(rx.adaptTo!)} $unit ($why)'
        '${at == null ? '' : ' · ${fmtDateTime(at)}'}';
  }

  /// Integer stepper row (hold seconds, sets).
  Widget _stepRow(ExerciseDef e, String label, Map<String, int> store, int min, int max, {String suffix = ''}) {
    return Row(
      children: <Widget>[
        SizedBox(width: 96, child: Text(label, style: TextStyle(color: kMuted, fontSize: 12.5, fontWeight: FontWeight.w700))),
        IconButton(
          onPressed: store[e.id]! > min
              ? () => setState(() {
                    store[e.id] = store[e.id]! - 1;
                    _dirty.add(e.id);
                  })
              : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 40,
          child: Text('${store[e.id]}$suffix', textAlign: TextAlign.center, style: TextStyle(color: kInk, fontWeight: FontWeight.w900, fontSize: 16)),
        ),
        IconButton(
          onPressed: store[e.id]! < max
              ? () => setState(() {
                    store[e.id] = store[e.id]! + 1;
                    _dirty.add(e.id);
                  })
              : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  /// Optional hard ROM ceiling above the target (switch + slider).
  Widget _maxLimitRow(ExerciseDef e) {
    final double? cur = _maxSafe[e.id];
    final double lo = _target[e.id]! + 5;
    final double hi = 180;
    final bool on = cur != null;
    final double val = clampD(cur ?? lo, lo, hi);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 96,
          child: Text(trG('Hard max ROM (optional)', 'حد أقصى للمدى (اختياري)'),
              style: TextStyle(color: kMuted, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
        Switch(
          value: on,
          onChanged: (bool v) => setState(() {
            _maxSafe[e.id] = v ? clampD(_target[e.id]! + 10, lo, hi) : null;
            _dirty.add(e.id);
          }),
        ),
        Expanded(
          child: on && hi > lo
              ? Slider(
                  value: val,
                  min: lo,
                  max: hi,
                  divisions: clampI(((hi - lo) / 5).round(), 1, 100),
                  activeColor: kRed,
                  label: '${val.round()}°',
                  onChanged: (double v) => setState(() {
                    _maxSafe[e.id] = (v / 5).round() * 5.0;
                    _dirty.add(e.id);
                  }),
                )
              : const SizedBox.shrink(),
        ),
        if (on) SizedBox(width: 52, child: Text('${val.round()}°', textAlign: TextAlign.end, style: TextStyle(color: kRed, fontWeight: FontWeight.w900))),
      ],
    );
  }

  Widget _row(BuildContext context, ExerciseDef e) {
    final bool prescribed = widget.patient.rehabPlan.containsKey(e.id);
    final String? adaptNote = _adaptCaption(widget.patient.rehabPlan[e.id]);
    final bool busy = _busy.contains(e.id);
    final double min = _minT(e);
    final double max = _maxT(e);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: prescribed ? kViolet : kBorder, width: prescribed ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(e.nameL, style: TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15)),
              TagChip(text: tx(e.joint), color: kBlue),
              TagChip(text: txf('Default {0}°', <Object?>[e.target.round()]), color: kMuted),
              if (prescribed) TagChip(text: tx('Prescribed'), color: kViolet),
            ],
          ),
          if (adaptNote != null) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.auto_graph, size: 15, color: kAmberText),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(adaptNote,
                      style: TextStyle(color: kAmberText, fontSize: 12, fontWeight: FontWeight.w700, height: 1.3)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              SizedBox(width: 96, child: Text(tx('Target angle'), style: TextStyle(color: kMuted, fontSize: 12.5, fontWeight: FontWeight.w700))),
              Expanded(
                child: Slider(
                  value: _target[e.id]!,
                  min: min,
                  max: max,
                  divisions: ((max - min) / 5).round(),
                  activeColor: kDark ? Colors.white : kPrimary,
                  label: '${_target[e.id]!.round()}°',
                  onChanged: (double v) => setState(() {
                    _target[e.id] = v;
                    _dirty.add(e.id);
                  }),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text('${_target[e.id]!.round()}°', textAlign: TextAlign.end, style: TextStyle(color: kInk, fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          Row(
            children: <Widget>[
              SizedBox(width: 96, child: Text(tx('Reps per set'), style: TextStyle(color: kMuted, fontSize: 12.5, fontWeight: FontWeight.w700))),
              IconButton(
                onPressed: _reps[e.id]! > 1 ? () => setState(() {
                  _reps[e.id] = _reps[e.id]! - 1;
                  _dirty.add(e.id);
                }) : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 40,
                child: Text('${_reps[e.id]}', textAlign: TextAlign.center, style: TextStyle(color: kInk, fontWeight: FontWeight.w900, fontSize: 16)),
              ),
              IconButton(
                onPressed: _reps[e.id]! < 50 ? () => setState(() {
                  _reps[e.id] = _reps[e.id]! + 1;
                  _dirty.add(e.id);
                }) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          _stepRow(e, trG('Hold time (0–10s)', 'مدة الثبات (0–10ث)'), _hold, 0, 10, suffix: 's'),
          _stepRow(e, trG('Sets', 'المجموعات'), _sets, 1, 10),
          Row(
            children: <Widget>[
              SizedBox(width: 96, child: Text(trG('Rest (s)', 'الراحة (ث)'), style: TextStyle(color: kMuted, fontSize: 12.5, fontWeight: FontWeight.w700))),
              Expanded(
                child: Slider(
                  value: _rest[e.id]!.toDouble(),
                  min: 15,
                  max: 180,
                  divisions: 33,
                  activeColor: kDark ? Colors.white : kPrimary,
                  label: '${_rest[e.id]}s',
                  onChanged: (double v) => setState(() {
                    _rest[e.id] = (v / 5).round() * 5;
                    _dirty.add(e.id);
                  }),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text('${_rest[e.id]}s', textAlign: TextAlign.end, style: TextStyle(color: kInk, fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          _maxLimitRow(e),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                onPressed: busy ? null : () => _saveEx(e),
                icon: const Icon(Icons.check),
                label: Text(tx('Apply to patient')),
              ),
              if (prescribed)
                FilledButton.icon(
                  onPressed: busy ? null : () => _resetEx(e),
                  icon: const Icon(Icons.restart_alt),
                  label: Text(tx('Reset to default')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// ADMIN ONLY: MANAGE APPROVED THERAPISTS (therapistInvites/{email})
// =============================================================================

class AdminInvitesCard extends StatefulWidget {
  const AdminInvitesCard({super.key, required this.me});

  final UserProfile me;

  @override
  State<AdminInvitesCard> createState() => _AdminInvitesCardState();
}

class _AdminInvitesCardState extends State<AdminInvitesCard> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _filter = TextEditingController();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream = Repo.therapistInvitesStream();
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _accessStream = Repo.therapistAccessStream();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _usersStream = Repo.allUsersStream();
  bool _busy = false;
  final Set<String> _roleBusy = <String>{};

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _filter.dispose();
    super.dispose();
  }

  InputDecoration _dec(String hint, {Widget? prefix}) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: kMuted),
        filled: true,
        fillColor: kPanelBg,
        prefixIcon: prefix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: kBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: kBorder)),
      );

  /// Input + action: stacked full-width on phones; on wider screens the field fills the row up to 420 px.
  Widget _inputRow(BuildContext context, Widget field, List<Widget> buttons) {
    if (isMobileWidth(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(width: double.infinity, child: field),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 8, children: buttons),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SizedBox(width: double.infinity, child: field),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(child: Wrap(spacing: 10, runSpacing: 8, children: buttons)),
      ],
    );
  }

  Widget _sectionTitle(String t) =>
      Text(t, style: TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15));

  // ------------------------------------------------------------ invite code
  String _randomCode() {
    const String chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final math.Random r = math.Random.secure();
    return List<String>.generate(10, (int _) => chars[r.nextInt(chars.length)]).join();
  }

  Future<void> _saveCode() async {
    if (_busy || !widget.me.isAdmin) return;
    final String code = Repo.normalizeInviteCode(sanitizeInput(_code.text, maxLen: 64));
    if (code.length < 6) {
      showTbSnack(context, trG('The invite code must be at least 6 characters.', 'يجب ألا يقل رمز الدعوة عن 6 أحرف.'),
          color: kRed, icon: Icons.error_outline);
      return;
    }
    setState(() => _busy = true);
    try {
      await Repo.saveTherapistAccessCode(code);
      if (!mounted) return;
      _code.clear();
      showTbSnack(context, trG('Therapist invite code saved and enabled.', 'تم حفظ رمز دعوة الأخصائي وتفعيله.'));
    } catch (e) {
      if (mounted) showTbSnack(context, friendlyError(e, where: 'saveInviteCode'), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearCode() async {
    if (_busy || !widget.me.isAdmin) return;
    setState(() => _busy = true);
    try {
      await Repo.clearTherapistAccessCode();
      if (mounted) {
        showTbSnack(context, trG('Invite code cleared — code registration is disabled.', 'تم مسح رمز الدعوة — التسجيل بالرمز معطّل.'));
      }
    } catch (e) {
      if (mounted) showTbSnack(context, friendlyError(e, where: 'clearInviteCode'), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _codeSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(trG('Therapist Invite Code', 'رمز دعوة الأخصائي')),
        const SizedBox(height: 4),
        Text(
          trG('Anyone who enters this code while registering as a therapist is approved (in addition to pre-approved emails).',
              'أي شخص يُدخل هذا الرمز عند التسجيل كأخصائي تتم الموافقة عليه (بالإضافة إلى البريد المعتمد مسبقاً).'),
          style: TextStyle(color: kMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _accessStream,
          builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
            final Map<String, dynamic>? d = snap.data?.data();
            final String code = ((d?['code'] ?? '') as Object).toString();
            final bool on = d?['enabled'] == true && code.isNotEmpty;
            return Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                TagChip(
                  text: on ? trG('Code ACTIVE', 'الرمز مفعّل') : trG('No active code', 'لا يوجد رمز مفعّل'),
                  color: on ? kGreen : kMuted,
                ),
                if (on) SelectableText(code, style: TextStyle(color: kInk, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        _inputRow(
          context,
          TextField(
            controller: _code,
            maxLength: 64,
            buildCounter: noCounter,
            style: TextStyle(color: kInk),
            onSubmitted: (_) => _saveCode(),
            decoration: _dec(trG('New invite code (min. 6 characters)', 'رمز دعوة جديد (6 أحرف على الأقل)'),
                prefix: const Icon(Icons.vpn_key, color: kPrimary)),
          ),
          <Widget>[
            FilledButton.icon(
              onPressed: _busy ? null : _saveCode,
              icon: const Icon(Icons.save),
              label: Text(trG('Set / Update Code', 'حفظ / تحديث الرمز')),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : () => setState(() => _code.text = _randomCode()),
              icon: const Icon(Icons.casino),
              label: Text(trG('Generate', 'إنشاء')),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _clearCode,
              icon: const Icon(Icons.delete_outline),
              label: Text(trG('Clear Code', 'مسح الرمز')),
            ),
          ],
        ),
      ],
    );
  }

  // ------------------------------------------------------------ email approvals
  Future<void> _approve() async {
    if (_busy || !widget.me.isAdmin) return;
    final String normalizedEmail = sanitizeInput(_email.text, maxLen: 254).trim().toLowerCase();
    if (!RegExp(r'^[^@\s/]+@[^@\s/]+\.[^@\s/]+$').hasMatch(normalizedEmail)) {
      showTbSnack(context, trG('Please enter a valid email address.', 'يرجى إدخال بريد إلكتروني صالح.'),
          color: kRed, icon: Icons.error_outline);
      return;
    }
    setState(() => _busy = true);
    try {
      await Repo.approveTherapist(normalizedEmail, widget.me.email);
      if (!mounted) return;
      _email.clear();
      showTbSnack(context, trG('Therapist approved: $normalizedEmail', 'تمت الموافقة على الأخصائي: $normalizedEmail'));
    } catch (e) {
      if (mounted) showTbSnack(context, friendlyError(e, where: 'approveTherapist'), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(String email) async {
    if (_busy || !widget.me.isAdmin) return;
    setState(() => _busy = true);
    try {
      await Repo.revokeTherapist(email);
      if (mounted) showTbSnack(context, trG('Approval revoked: $email', 'تم إلغاء الموافقة: $email'));
    } catch (e) {
      if (mounted) showTbSnack(context, friendlyError(e, where: 'revokeTherapist'), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _emailSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(trG('Pre-approved Therapist Emails', 'بريد الأخصائيين المعتمد مسبقاً')),
        const SizedBox(height: 4),
        Text(
          trG('Emails listed here (and your own) can register as a therapist without a code.',
              'البريد الإلكتروني المدرج هنا (وبريدك) يمكنه التسجيل كأخصائي بدون رمز.'),
          style: TextStyle(color: kMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        _inputRow(
          context,
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            style: TextStyle(color: kInk),
            onSubmitted: (_) => _approve(),
            decoration: _dec('therapist@example.com'),
          ),
          <Widget>[
            FilledButton.icon(
              onPressed: _busy ? null : _approve,
              icon: const Icon(Icons.verified_user),
              label: Text(trG('Approve Therapist', 'الموافقة على أخصائي')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _stream,
          builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
            if (snap.hasError) {
              return Text(friendlyError(snap.error, where: 'therapistInvites'), style: const TextStyle(color: kRed));
            }
            if (!snap.hasData) {
              return const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator(color: kPrimary)),
              );
            }
            final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = snap.data!.docs;
            if (docs.isEmpty) {
              return Text(trG('No approved therapists yet.', 'لا يوجد أخصائيون معتمدون بعد.'), style: TextStyle(color: kMuted));
            }
            return Column(
              children: docs.map((QueryDocumentSnapshot<Map<String, dynamic>> d) {
                final String email = ((d.data()['email'] as String?) ?? d.id);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: kSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorder),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.person, color: kPrimary, size: tbIcon(context, 20)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(email, style: TextStyle(color: kInk, fontWeight: FontWeight.w700))),
                      TextButton.icon(
                        onPressed: _busy ? null : () => _revoke(d.id),
                        icon: const Icon(Icons.person_remove, color: kRed),
                        label: Text(trG('Revoke', 'إلغاء الموافقة'), style: const TextStyle(color: kRed)),
                      ),
                    ],
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  // ------------------------------------------------------------ registered users + roles
  Future<void> _toggleRole(String uid, String name, String currentRole) async {
    if (!widget.me.isAdmin || uid == widget.me.uid || _roleBusy.contains(uid)) return;
    final String next = currentRole == 'therapist' ? 'patient' : 'therapist';
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: kPanelBg,
        title: Text(next == 'therapist' ? trG('Promote to Therapist?', 'ترقية إلى أخصائي؟') : trG('Set as Patient?', 'تحويل إلى مريض؟'),
            style: TextStyle(color: kInk, fontWeight: FontWeight.w800)),
        content: Text(
          next == 'therapist'
              ? trG('$name will get full access to the Doctor Dashboard and all patient data.',
                  'سيحصل $name على صلاحية كاملة للوحة الطبيب وبيانات جميع المرضى.')
              : trG('$name will lose therapist access and become a patient.', 'سيفقد $name صلاحية الأخصائي ويصبح مريضاً.'),
          style: TextStyle(color: kInk),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trG('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(trG('Confirm', 'تأكيد'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _roleBusy.add(uid));
    try {
      await Repo.setUserRole(uid, next);
      if (mounted) {
        showTbSnack(context,
            next == 'therapist' ? trG('$name is now a therapist.', 'أصبح $name أخصائياً.') : trG('$name is now a patient.', 'أصبح $name مريضاً.'));
      }
    } catch (e) {
      if (mounted) showTbSnack(context, friendlyError(e, where: 'setUserRole'), color: kRed, icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _roleBusy.remove(uid));
    }
  }

  Widget _usersSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(trG('Registered Users', 'المستخدمون المسجلون')),
        const SizedBox(height: 8),
        _inputRow(
          context,
          TextField(
            controller: _filter,
            style: TextStyle(color: kInk),
            onChanged: (_) => setState(() {}),
            decoration: _dec(trG('Search name or email…', 'ابحث بالاسم أو البريد…'), prefix: Icon(Icons.search, color: kMuted)),
          ),
          const <Widget>[],
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _usersStream,
          builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
            if (snap.hasError) {
              return Text(friendlyError(snap.error, where: 'users'), style: const TextStyle(color: kRed));
            }
            if (!snap.hasData) {
              return const Padding(
                padding: EdgeInsets.all(8),
                child: Center(child: CircularProgressIndicator(color: kPrimary)),
              );
            }
            final String q = _filter.text.trim().toLowerCase();
            final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = snap.data!.docs.where((QueryDocumentSnapshot<Map<String, dynamic>> d) {
              if (q.isEmpty) return true;
              final Map<String, dynamic> m = d.data();
              return '${m['name'] ?? ''}'.toLowerCase().contains(q) || '${m['email'] ?? ''}'.toLowerCase().contains(q);
            }).toList()
              ..sort((QueryDocumentSnapshot<Map<String, dynamic>> a, QueryDocumentSnapshot<Map<String, dynamic>> b) =>
                  '${a.data()['name'] ?? ''}'.toLowerCase().compareTo('${b.data()['name'] ?? ''}'.toLowerCase()));
            if (docs.isEmpty) {
              return Text(trG('No users found.', 'لا يوجد مستخدمون.'), style: TextStyle(color: kMuted));
            }
            return Column(
              children: docs.map((QueryDocumentSnapshot<Map<String, dynamic>> d) {
                final Map<String, dynamic> m = d.data();
                final String name = (m['name'] ?? '—').toString();
                final String email = (m['email'] ?? '').toString();
                final String role = (m['role'] ?? 'patient').toString();
                final bool isTherapistRole = role == 'therapist';
                // The admin's own account can never be changed from here.
                final bool isSelf = d.id == widget.me.uid || email.trim().toLowerCase() == kAdminEmail.trim().toLowerCase();
                final bool rowBusy = _roleBusy.contains(d.id);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(isTherapistRole ? Icons.medical_services : Icons.accessibility_new, color: kPrimary, size: tbIcon(context, 20)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kInk, fontWeight: FontWeight.w800)),
                                Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 12)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          TagChip(
                            text: isTherapistRole ? trG('Therapist', 'أخصائي') : trG('Patient', 'مريض'),
                            color: isTherapistRole ? kViolet : kBlue,
                          ),
                        ],
                      ),
                      if (!isSelf) ...<Widget>[
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FilledButton.icon(
                            onPressed: rowBusy ? null : () => _toggleRole(d.id, name, role),
                            icon: Icon(isTherapistRole ? Icons.person_remove_alt_1 : Icons.workspace_premium),
                            label: Text(isTherapistRole ? trG('Set as Patient', 'تحويل إلى مريض') : trG('Promote to Therapist', 'ترقية إلى أخصائي')),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: trG('Manage Therapists & Users', 'إدارة الأخصائيين والمستخدمين'),
      icon: Icons.admin_panel_settings,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _codeSection(context),
          Divider(height: 28, color: kBorder),
          _emailSection(context),
          Divider(height: 28, color: kBorder),
          _usersSection(context),
        ],
      ),
    );
  }
}