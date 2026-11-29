import 'dart:math';

import 'package:intl/intl.dart';

import '../models/models.dart';

final _rupees =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

class ContactPlan {
  final DateTime when;
  final ActionChannel channel;
  final String why;
  final double recoveryProbability;
  final int priorityScore;

  const ContactPlan({
    required this.when,
    required this.channel,
    required this.why,
    required this.recoveryProbability,
    required this.priorityScore,
  });
}

/// Payday-aware follow-up engine.
///
/// The core insight from the Munim deck: a reminder sent on the day money
/// lands in the customer's hands gets paid; the same reminder three days later
/// gets ignored. This picks *when* and *how* to contact, per customer.
class Scheduler {
  /// Next occurrence of the customer's payday, from [from].
  static DateTime nextPayday(Customer c, DateTime from) {
    final thisMonth = _clampDay(from.year, from.month, c.paydayDayOfMonth);
    if (!thisMonth.isBefore(DateTime(from.year, from.month, from.day))) {
      return thisMonth;
    }
    final nm = from.month == 12 ? 1 : from.month + 1;
    final ny = from.month == 12 ? from.year + 1 : from.year;
    return _clampDay(ny, nm, c.paydayDayOfMonth);
  }

  static DateTime _clampDay(int y, int m, int day) {
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, min(day, last));
  }

  /// Best hour to reach this customer, inferred from their profile.
  static int _bestHour(Customer c) {
    // Salaried profiles answer in the evening; shop owners mid-morning.
    if (c.paydayDayOfMonth <= 7) return 18; // salaried, after work
    if (c.riskBand >= 4) return 11; // chase early in the day, more attempts left
    return 17;
  }

  /// Probability this contact converts to money, 0–1.
  static double recoveryProbability(Customer c, DateTime when) {
    var p = switch (c.riskBand) {
      1 => 0.92,
      2 => 0.81,
      3 => 0.64,
      4 => 0.41,
      _ => 0.22,
    };
    // Contacting on or within 2 days after payday is materially better.
    final payday = nextPayday(c, when);
    final delta = when.difference(payday).inDays.abs();
    if (delta == 0) {
      p += 0.14;
    } else if (delta <= 2) {
      p += 0.08;
    } else if (delta > 10) {
      p -= 0.09;
    }
    // Deep overdue decays recovery.
    p -= (c.daysOverdue / 100).clamp(0, 0.25);
    // Unconfirmed entries mean a likely dispute.
    if (c.unconfirmedCount > 0) p -= 0.12;
    return p.clamp(0.05, 0.97);
  }

  /// Channel escalation ladder — cheapest, politest channel that still works.
  static ActionChannel pickChannel(Customer c) {
    if (c.unconfirmedCount > 0) return ActionChannel.inApp;
    if (c.remindersSentThisWeek == 0) return ActionChannel.whatsapp;
    if (c.remindersSentThisWeek == 1) return ActionChannel.voiceCall;
    if (c.daysOverdue > 20) return ActionChannel.voiceCall;
    return ActionChannel.sms;
  }

  static ContactPlan plan(Customer c, {DateTime? from}) {
    final now = from ?? DateTime.now();
    final payday = nextPayday(c, now);
    final channel = pickChannel(c);
    final hour = _bestHour(c);

    DateTime when;
    String why;

    final daysToPayday = payday.difference(DateTime(now.year, now.month, now.day)).inDays;

    if (c.unconfirmedCount > 0) {
      when = DateTime(now.year, now.month, now.day, hour);
      final unconfirmed = c.entries
          .where((e) => !e.customerConfirmed)
          .fold(0.0, (s, e) => s + e.amount);
      why = 'Entries worth ${_rupees.format(unconfirmed)} are not confirmed by ${c.name}. '
          'Munim asks for confirmation first instead of chasing a disputed amount.';
    } else if (daysToPayday == 0) {
      when = DateTime(now.year, now.month, now.day, hour);
      why = '${c.name}\'s income lands today (day ${c.paydayDayOfMonth} of the month). '
          'This is the single highest-conversion moment of their cycle.';
    } else if (daysToPayday <= 2) {
      when = DateTime(payday.year, payday.month, payday.day, hour);
      why = 'Payday is in $daysToPayday day${daysToPayday == 1 ? '' : 's'}. Munim holds the reminder '
          'until then rather than spending a contact on an empty wallet.';
    } else if (c.daysOverdue > 25) {
      when = DateTime(now.year, now.month, now.day, hour);
      why = '${daysLabel(c.daysOverdue)} overdue — too long to wait for the next payday. '
          'Munim opens a settlement conversation now and offers instalments.';
    } else if (c.avgDaysLate > 8) {
      final lead = DateTime(payday.year, payday.month, payday.day, hour)
          .subtract(const Duration(days: 1));
      when = lead;
      why = '${c.name} pays on average ${c.avgDaysLate.toStringAsFixed(1)} days late. '
          'Munim moves the nudge to the evening *before* payday so the amount is set aside first.';
    } else {
      when = DateTime(payday.year, payday.month, payday.day, hour);
      why = 'Scheduled for payday (day ${c.paydayDayOfMonth}). ${c.name} usually settles within '
          '${c.avgDaysLate.toStringAsFixed(1)} days of money arriving.';
    }

    final p = recoveryProbability(c, when);
    final score = (c.outstanding * p / 100).round() +
        (c.daysOverdue > 0 ? 10 : 0) +
        (daysToPayday == 0 ? 25 : 0);

    return ContactPlan(
      when: when,
      channel: channel,
      why: why,
      recoveryProbability: p,
      priorityScore: score,
    );
  }

  /// Today's work queue, highest expected recovery first.
  static List<MapEntry<Customer, ContactPlan>> buildQueue(List<Customer> customers) {
    final live = customers.where((c) => c.outstanding > 0).toList();
    final plans = live.map((c) => MapEntry(c, plan(c))).toList()
      ..sort((a, b) => b.value.priorityScore.compareTo(a.value.priorityScore));
    return plans;
  }

  /// Expected money recovered over the next 7 days if the queue runs as planned.
  static double expectedRecovery(List<Customer> customers) {
    return buildQueue(customers)
        .where((e) => e.value.when.difference(DateTime.now()).inDays <= 7)
        .fold(0.0, (s, e) => s + e.key.outstanding * e.value.recoveryProbability);
  }
}
