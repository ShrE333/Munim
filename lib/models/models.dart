import 'package:flutter/material.dart';

/// "1 day" / "5 days" — avoids the classic "1 days overdue" bug.
String daysLabel(int n) => '$n day${n == 1 ? '' : 's'}';

// ─────────────────────────────── Merchant ───────────────────────────────

class Merchant {
  final String id;
  final String shopName;
  final String ownerName;
  final String phone;
  final String address;
  final String upiId;
  final String category;
  final bool soundboxActive;
  final String preferredLanguage;

  const Merchant({
    required this.id,
    required this.shopName,
    required this.ownerName,
    required this.phone,
    required this.address,
    required this.upiId,
    required this.category,
    this.soundboxActive = true,
    this.preferredLanguage = 'Hinglish',
  });

  Merchant copyWith({String? preferredLanguage, bool? soundboxActive}) => Merchant(
        id: id,
        shopName: shopName,
        ownerName: ownerName,
        phone: phone,
        address: address,
        upiId: upiId,
        category: category,
        soundboxActive: soundboxActive ?? this.soundboxActive,
        preferredLanguage: preferredLanguage ?? this.preferredLanguage,
      );
}

// ─────────────────────────────── Payments ───────────────────────────────

enum PayMethod { upi, card, wallet, netbanking, cash }

extension PayMethodX on PayMethod {
  String get label => switch (this) {
        PayMethod.upi => 'UPI',
        PayMethod.card => 'Card',
        PayMethod.wallet => 'Paytm Wallet',
        PayMethod.netbanking => 'Net Banking',
        PayMethod.cash => 'Cash',
      };
  IconData get icon => switch (this) {
        PayMethod.upi => Icons.qr_code_rounded,
        PayMethod.card => Icons.credit_card_rounded,
        PayMethod.wallet => Icons.account_balance_wallet_rounded,
        PayMethod.netbanking => Icons.account_balance_rounded,
        PayMethod.cash => Icons.payments_rounded,
      };
}

enum TxnStatus { success, pending, failed, refunded }

extension TxnStatusX on TxnStatus {
  String get label => switch (this) {
        TxnStatus.success => 'Success',
        TxnStatus.pending => 'Pending',
        TxnStatus.failed => 'Failed',
        TxnStatus.refunded => 'Refunded',
      };
}

class Txn {
  final String id;
  final String payerName;
  final String payerVpa;
  final double amount;
  final DateTime at;
  final PayMethod method;
  final TxnStatus status;
  final String rrn;
  final double mdrFee;
  final bool settled;
  final String? note;

  const Txn({
    required this.id,
    required this.payerName,
    required this.payerVpa,
    required this.amount,
    required this.at,
    required this.method,
    required this.status,
    required this.rrn,
    this.mdrFee = 0,
    this.settled = true,
    this.note,
  });
}

// ─────────────────────────────── Khata / Udhaar ───────────────────────────────

enum UdhaarState { open, promised, partPaid, cleared, overdue }

extension UdhaarStateX on UdhaarState {
  String get label => switch (this) {
        UdhaarState.open => 'Open',
        UdhaarState.promised => 'Promise to pay',
        UdhaarState.partPaid => 'Part paid',
        UdhaarState.cleared => 'Cleared',
        UdhaarState.overdue => 'Overdue',
      };
}

class UdhaarEntry {
  final String id;
  final double amount;
  final DateTime at;
  final String items;
  final bool customerConfirmed;
  final String? confirmationRef;

  const UdhaarEntry({
    required this.id,
    required this.amount,
    required this.at,
    required this.items,
    this.customerConfirmed = false,
    this.confirmationRef,
  });
}

class Repayment {
  final String id;
  final double amount;
  final DateTime at;
  final String via;
  const Repayment({
    required this.id,
    required this.amount,
    required this.at,
    required this.via,
  });
}

class Customer {
  final String id;
  final String name;
  final String phone;
  final String language;

  /// 1 = very reliable, 5 = chronic defaulter.
  final int riskBand;

  /// Day of month income typically lands. Powers payday-aware follow-ups.
  final int paydayDayOfMonth;

  /// Average days late historically.
  final double avgDaysLate;
  final List<UdhaarEntry> entries;
  final List<Repayment> repayments;
  final DateTime dueDate;
  final UdhaarState state;
  final bool consentGiven;
  final DateTime? promiseDate;
  final int remindersSentThisWeek;
  final DateTime? lastContactedAt;

  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    required this.language,
    required this.riskBand,
    required this.paydayDayOfMonth,
    required this.avgDaysLate,
    required this.entries,
    required this.repayments,
    required this.dueDate,
    required this.state,
    this.consentGiven = true,
    this.promiseDate,
    this.remindersSentThisWeek = 0,
    this.lastContactedAt,
  });

  double get totalGiven => entries.fold(0.0, (s, e) => s + e.amount);
  double get totalPaid => repayments.fold(0.0, (s, r) => s + r.amount);
  double get outstanding =>
      (totalGiven - totalPaid).clamp(0, double.infinity).toDouble();
  bool get isOverdue => outstanding > 0 && DateTime.now().isAfter(dueDate);
  int get daysOverdue =>
      isOverdue ? DateTime.now().difference(dueDate).inDays : 0;
  bool get allConfirmed => entries.every((e) => e.customerConfirmed);
  int get unconfirmedCount => entries.where((e) => !e.customerConfirmed).length;

  Customer copyWith({
    String? name,
    String? phone,
    String? language,
    List<UdhaarEntry>? entries,
    List<Repayment>? repayments,
    UdhaarState? state,
    DateTime? dueDate,
    DateTime? promiseDate,
    int? remindersSentThisWeek,
    DateTime? lastContactedAt,
    bool? consentGiven,
    /// Promise dates have to be removable, not just replaceable — a customer
    /// who breaks a promise has none. A null `promiseDate` cannot express
    /// that on its own, since null means "leave it alone".
    bool clearPromise = false,
  }) =>
      Customer(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        language: language ?? this.language,
        riskBand: riskBand,
        paydayDayOfMonth: paydayDayOfMonth,
        avgDaysLate: avgDaysLate,
        entries: entries ?? this.entries,
        repayments: repayments ?? this.repayments,
        dueDate: dueDate ?? this.dueDate,
        state: state ?? this.state,
        consentGiven: consentGiven ?? this.consentGiven,
        promiseDate: clearPromise ? null : (promiseDate ?? this.promiseDate),
        remindersSentThisWeek:
            remindersSentThisWeek ?? this.remindersSentThisWeek,
        lastContactedAt: lastContactedAt ?? this.lastContactedAt,
      );
}

// ─────────────────────────────── Settlements ───────────────────────────────

class SettlementLine {
  final String label;
  final double amount;
  final bool isDeduction;
  final String explain;
  const SettlementLine(
    this.label,
    this.amount, {
    this.isDeduction = false,
    this.explain = '',
  });
}

class Settlement {
  final String id;
  final DateTime cycleDate;
  final DateTime? creditedAt;
  final double grossSales;
  final List<SettlementLine> lines;
  final String utr;
  final String bankAccount;
  final bool credited;

  const Settlement({
    required this.id,
    required this.cycleDate,
    required this.creditedAt,
    required this.grossSales,
    required this.lines,
    required this.utr,
    required this.bankAccount,
    required this.credited,
  });

  double get deductions =>
      lines.where((l) => l.isDeduction).fold(0.0, (s, l) => s + l.amount);
  double get netCredited => grossSales - deductions;
}

// ─────────────────────────────── Lending ───────────────────────────────

enum LoanDecision { offered, needsInfo, declined, active }

class LoanOffer {
  final String id;
  final String lender;
  final double maxAmount;
  final double interestAnnual;
  final int tenureMonths;
  final double processingFeePct;
  final LoanDecision decision;
  final List<String> reasons;
  final List<String> improveSteps;
  final double emi;

  const LoanOffer({
    required this.id,
    required this.lender,
    required this.maxAmount,
    required this.interestAnnual,
    required this.tenureMonths,
    required this.processingFeePct,
    required this.decision,
    required this.reasons,
    required this.improveSteps,
    required this.emi,
  });

  double get totalRepayable => emi * tenureMonths;
  double get totalInterest => totalRepayable - maxAmount;
  double get processingFee => maxAmount * processingFeePct / 100;
}

// ─────────────────────────────── Munim agent ───────────────────────────────

enum ActionChannel { voiceCall, whatsapp, sms, paymentLink, soundbox, inApp }

extension ActionChannelX on ActionChannel {
  String get label => switch (this) {
        ActionChannel.voiceCall => 'AI voice call',
        ActionChannel.whatsapp => 'WhatsApp',
        ActionChannel.sms => 'SMS',
        ActionChannel.paymentLink => 'Payment link',
        ActionChannel.soundbox => 'Soundbox',
        ActionChannel.inApp => 'In-app',
      };
  IconData get icon => switch (this) {
        ActionChannel.voiceCall => Icons.phone_in_talk_rounded,
        ActionChannel.whatsapp => Icons.chat_rounded,
        ActionChannel.sms => Icons.sms_rounded,
        ActionChannel.paymentLink => Icons.link_rounded,
        ActionChannel.soundbox => Icons.speaker_rounded,
        ActionChannel.inApp => Icons.notifications_active_rounded,
      };
}

enum ActionStatus { queued, scheduled, running, done, failed, blocked, escalated }

extension ActionStatusX on ActionStatus {
  String get label => switch (this) {
        ActionStatus.queued => 'Queued',
        ActionStatus.scheduled => 'Scheduled',
        ActionStatus.running => 'In progress',
        ActionStatus.done => 'Completed',
        ActionStatus.failed => 'Failed',
        ActionStatus.blocked => 'Held by guardrail',
        ActionStatus.escalated => 'Escalated to you',
      };
}

class AgentAction {
  final String id;
  final String customerId;
  final String customerName;
  final ActionChannel channel;
  final ActionStatus status;
  final DateTime scheduledFor;
  final DateTime createdAt;
  final String intent;
  final String rationale;
  final String? outcome;
  final double? amount;
  final List<String> guardrails;

  const AgentAction({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.channel,
    required this.status,
    required this.scheduledFor,
    required this.createdAt,
    required this.intent,
    required this.rationale,
    this.outcome,
    this.amount,
    this.guardrails = const [],
  });

  AgentAction copyWith({
    ActionStatus? status,
    String? outcome,
    DateTime? scheduledFor,
  }) =>
      AgentAction(
        id: id,
        customerId: customerId,
        customerName: customerName,
        channel: channel,
        status: status ?? this.status,
        scheduledFor: scheduledFor ?? this.scheduledFor,
        createdAt: createdAt,
        intent: intent,
        rationale: rationale,
        outcome: outcome ?? this.outcome,
        amount: amount,
        guardrails: guardrails,
      );
}

enum Speaker { merchant, munim }

class QuickReply {
  final String label;
  final String send;
  const QuickReply(this.label, this.send);
}

/// A card the agent can attach under a reply (settlement breakdown, EMI table…).
enum AttachmentKind { none, settlement, loan, collectionPlan, customerCard, chart }

class ChatMessage {
  final String id;
  final Speaker speaker;
  final String text;
  final DateTime at;
  final bool viaVoice;

  /// Tool calls the agent made, shown as a transparency trail.
  final List<String> toolTrace;
  final List<QuickReply> quickReplies;
  final AttachmentKind attachment;
  final String? attachmentRef;

  const ChatMessage({
    required this.id,
    required this.speaker,
    required this.text,
    required this.at,
    this.viaVoice = false,
    this.toolTrace = const [],
    this.quickReplies = const [],
    this.attachment = AttachmentKind.none,
    this.attachmentRef,
  });
}

/// One day of collection history, for the dashboard chart.
class DayStat {
  final DateTime day;
  final double collected;
  final double udhaarGiven;
  const DayStat(this.day, this.collected, this.udhaarGiven);
}
