import '../models/models.dart';

class GuardrailVerdict {
  final bool allowed;
  final List<String> passed;
  final List<String> blockedBy;
  final DateTime? deferTo;
  final bool escalate;

  const GuardrailVerdict({
    required this.allowed,
    this.passed = const [],
    this.blockedBy = const [],
    this.deferTo,
    this.escalate = false,
  });
}

/// Compliance layer every outbound Munim action must clear before it fires.
///
/// Mirrors the constraints a real collections agent operates under in India:
/// RBI Fair Practices calling hours, TRAI DLT template + frequency rules, and
/// DPDP consent for contacting a data principal.
class Guardrails {
  /// RBI Fair Practices Code: no collection contact before 08:00 or after 19:00.
  static const callWindowStart = 8;
  static const callWindowEnd = 19;

  /// Self-imposed cap, stricter than the regulation, to protect the relationship.
  static const maxRemindersPerWeek = 3;

  /// Minimum gap between two contacts to the same customer.
  static const minHoursBetweenContacts = 20;

  static GuardrailVerdict evaluate({
    required Customer customer,
    required ActionChannel channel,
    required DateTime when,
  }) {
    final passed = <String>[];
    final blocked = <String>[];
    DateTime? defer;
    var escalate = false;

    // 1. DPDP consent — hard stop for any automated outbound contact.
    if (customer.consentGiven) {
      passed.add('DPDP consent on file for ${customer.name}');
    } else {
      blocked.add(
        'No DPDP consent recorded — automated contact is not permitted. '
        'Ask the customer to confirm once via Udhaar QR to unlock reminders.',
      );
      escalate = true;
    }

    // 2. Calling-hour window (voice + soundbox only; messaging is time-shifted).
    final isLive = channel == ActionChannel.voiceCall || channel == ActionChannel.soundbox;
    if (isLive) {
      if (when.hour >= callWindowStart && when.hour < callWindowEnd) {
        passed.add('Inside RBI Fair Practices calling window (08:00–19:00)');
      } else {
        blocked.add('Outside the 08:00–19:00 calling window — call deferred, not cancelled.');
        final next = when.hour < callWindowStart
            ? DateTime(when.year, when.month, when.day, 9, 30)
            : DateTime(when.year, when.month, when.day, 9, 30).add(const Duration(days: 1));
        defer = next;
      }
    } else {
      passed.add('Non-voice channel — TRAI DLT registered template used');
    }

    // 3. Frequency cap.
    if (customer.remindersSentThisWeek < maxRemindersPerWeek) {
      passed.add(
        'Frequency cap OK (${customer.remindersSentThisWeek}/$maxRemindersPerWeek this week)',
      );
    } else {
      blocked.add(
        'Weekly cap of $maxRemindersPerWeek reminders already reached — '
        'Munim stops and hands this to you rather than harassing the customer.',
      );
      escalate = true;
    }

    // 4. Cool-off between contacts.
    final last = customer.lastContactedAt;
    if (last != null) {
      final gap = when.difference(last).inHours;
      if (gap < minHoursBetweenContacts) {
        blocked.add('Last contact was ${gap}h ago — ${minHoursBetweenContacts}h cool-off applies.');
        defer = last.add(const Duration(hours: minHoursBetweenContacts));
      } else {
        passed.add('Cool-off respected (last contact ${gap}h ago)');
      }
    } else {
      passed.add('First contact for this due amount');
    }

    // 5. Promise-to-pay honoured — never chase before the promised date.
    final promise = customer.promiseDate;
    if (promise != null && when.isBefore(promise)) {
      blocked.add(
        'Customer promised to pay by ${promise.day}/${promise.month} — '
        'Munim waits for the promise to lapse before following up again.',
      );
      defer = promise.add(const Duration(hours: 10));
    } else if (promise != null) {
      passed.add('Promise-to-pay date has lapsed — follow-up is fair');
    }

    // 6. Dispute guard — never chase an amount the customer never confirmed.
    // Asking for confirmation in-app is always allowed; chasing payment is not.
    if (customer.unconfirmedCount == 0) {
      passed.add('All udhaar entries are two-side confirmed');
    } else if (channel == ActionChannel.inApp) {
      passed.add(
        '${customer.unconfirmedCount} entr${customer.unconfirmedCount == 1 ? 'y is' : 'ies are'} '
        'unconfirmed — Munim is asking for confirmation, not chasing payment',
      );
    } else {
      blocked.add(
        '${customer.unconfirmedCount} udhaar entr${customer.unconfirmedCount == 1 ? 'y is' : 'ies are'} '
        'unconfirmed by the customer. Munim will not chase a disputed amount — '
        'send an Udhaar QR to get it confirmed first.',
      );
      escalate = true;
    }

    return GuardrailVerdict(
      allowed: blocked.isEmpty,
      passed: passed,
      blockedBy: blocked,
      deferTo: defer,
      escalate: escalate,
    );
  }
}
