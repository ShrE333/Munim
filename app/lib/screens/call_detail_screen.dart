import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// One call Munim placed: what was said, what was promised, and the recording.
///
/// The recording is the part that matters for trust. A merchant handing their
/// customer relationships to an agent needs to hear what it actually said in
/// their name, not read a summary of it.
class CallDetailScreen extends StatefulWidget {
  const CallDetailScreen({super.key, required this.callId, this.knownName});

  final String callId;

  /// Shown in the title bar while the detail loads, so the screen does not
  /// open on a blank header.
  final String? knownName;

  @override
  State<CallDetailScreen> createState() => _CallDetailScreenState();
}

class _CallDetailScreenState extends State<CallDetailScreen> {
  final _player = AudioPlayer();

  CallDetail? _detail;
  String? _error;
  bool _loading = true;

  PlayerState _playback = PlayerState.stopped;
  Duration _position = Duration.zero;
  Duration _length = Duration.zero;

  @override
  void initState() {
    super.initState();
    _load();

    _player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playback = s);
    });
    _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _length = d);
    });
    _player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _position = p);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await ApiClient.instance.call(widget.callId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _detail = res.value;
      _error = res.ok ? null : res.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Text(d?.call.customerName ?? widget.knownName ?? 'Call'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : d == null
              ? EmptyState(
                  icon: Icons.phone_missed_rounded,
                  title: 'Call unavailable',
                  body: _error ?? 'The backend did not return this call.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 30),
                  children: [
                    _summary(d),
                    if (d.error != null && d.error!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _errorCard(d.error!),
                    ],
                    if (d.recordingUrl != null) ...[
                      const SizedBox(height: 12),
                      _recording(d.recordingUrl!),
                    ],
                    if (d.paymentLink != null) ...[
                      const SizedBox(height: 12),
                      _paymentLink(d),
                    ],
                    if (d.transcript.isNotEmpty) ...[
                      const SectionHeader('What was said'),
                      _transcript(d),
                    ],
                  ],
                ),
    );
  }

  Widget _summary(CallDetail d) {
    final c = d.call;
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(c.customerName, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.customerName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    if (c.createdAt != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('d MMM, h:mm a').format(c.createdAt!),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Pill(c.status, color: _statusColor(c.status)),
            ],
          ),
          if (c.summary != null && c.summary!.isNotEmpty) ...[
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                c.summary!,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.ink,
                  height: 1.55,
                ),
              ),
            ),
          ],
          if (c.promiseDate != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.handshake_rounded,
                    size: 17, color: AppColors.success),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Promised to pay by '
                    '${DateFormat('d MMM').format(c.promiseDate!)}. Munim will '
                    'stay quiet until then.',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.success,
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Why the call failed, when it did. Shown rather than swallowed: a call
  /// that silently never happened leaves the merchant believing a customer
  /// was contacted when they were not.
  Widget _errorCard(String err) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.dangerTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded,
                size: 18, color: AppColors.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'This call did not go through',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.danger,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    err,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.danger,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _recording(String url) {
    final playing = _playback == PlayerState.playing;
    final total = _length.inMilliseconds;
    final at = _position.inMilliseconds.clamp(0, total == 0 ? 1 : total);

    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.graphic_eq_rounded, size: 17, color: AppColors.navy),
              SizedBox(width: 8),
              Text(
                'Recording',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              IconButton.filled(
                onPressed: () => _toggle(url),
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Slider(
                      value: total == 0 ? 0 : at.toDouble(),
                      max: total == 0 ? 1 : total.toDouble(),
                      onChanged: total == 0
                          ? null
                          : (v) =>
                              _player.seek(Duration(milliseconds: v.round())),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_clock(_position), style: _timeStyle),
                          Text(
                            total == 0 ? '--:--' : _clock(_length),
                            style: _timeStyle,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _paymentLink(CallDetail d) {
    final paid = d.paid;
    return PCard(
      onTap: () => launchUrl(
        Uri.parse(d.paymentLink!),
        mode: LaunchMode.externalApplication,
      ),
      child: Row(
        children: [
          Icon(
            paid ? Icons.check_circle_rounded : Icons.link_rounded,
            size: 18,
            color: paid ? AppColors.success : AppColors.cyanDark,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  paid
                      ? 'Paid through the link Munim sent'
                      : 'Payment link sent to the customer',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: paid ? AppColors.success : AppColors.ink,
                  ),
                ),
                if (!paid && d.paymentStatus != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Status: ${d.paymentStatus}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Icon(Icons.open_in_new_rounded,
              size: 16, color: AppColors.inkFaint),
        ],
      ),
    );
  }

  Widget _transcript(CallDetail d) => Column(
        children: [
          for (final line in d.transcript)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: line.isAgent
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end,
                children: [
                  if (line.isAgent) ...[
                    const MunimAvatar(size: 28),
                    const SizedBox(width: 9),
                  ],
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 13, vertical: 10),
                      decoration: BoxDecoration(
                        color: line.isAgent ? Colors.white : AppColors.skyTint,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (line.speaker.isNotEmpty) ...[
                            Text(
                              line.speaker,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: line.isAgent
                                    ? AppColors.munim
                                    : AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 3),
                          ],
                          Text(
                            line.text,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.ink,
                              height: 1.5,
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
      );

  Future<void> _toggle(String url) async {
    if (_playback == PlayerState.playing) {
      await _player.pause();
      return;
    }
    try {
      // Resume rather than restart when the merchant paused mid-call.
      if (_playback == PlayerState.paused) {
        await _player.resume();
      } else {
        await _player.play(UrlSource(url));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Could not play the recording: $e')));
    }
  }

  static const _timeStyle =
      TextStyle(fontSize: 11, color: AppColors.inkFaint);

  static String _clock(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static Color _statusColor(String s) => switch (s) {
        'completed' || 'answered' || 'paid' => AppColors.success,
        'promised' => AppColors.cyanDark,
        'no_answer' || 'failed' => AppColors.warn,
        'escalated' || 'disputed' => AppColors.danger,
        _ => AppColors.inkFaint,
      };
}
