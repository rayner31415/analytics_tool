import 'package:flutter/foundation.dart';

enum AccountPlan {
  starter('Starter', 5, 100000),
  growth('Growth', 25, 1000000),
  enterprise('Enterprise', 150, 10000000);

  const AccountPlan(this.label, this.seatLimit, this.monthlyEventQuota);
  final String label;
  final int seatLimit;
  final int monthlyEventQuota;
}

enum AccountStatus {
  active('Ativa'),
  trial('Trial'),
  suspended('Suspensa');

  const AccountStatus(this.label);
  final String label;
}

/// Domain model for a tenant / workspace / customer account.
@immutable
class OrganizationAccount {
  const OrganizationAccount({
    required this.id,
    required this.name,
    required this.slug,
    required this.ownerEmail,
    required this.plan,
    required this.status,
    required this.activeSeats,
    required this.monthlyEventsUsed,
    required this.region,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String slug;
  final String ownerEmail;
  final AccountPlan plan;
  final AccountStatus status;
  final int activeSeats;
  final int monthlyEventsUsed;
  final String region;
  final DateTime createdAt;

  double get quotaUsageRatio {
    if (plan.monthlyEventQuota == 0) return 0;
    return (monthlyEventsUsed / plan.monthlyEventQuota).clamp(0, 1).toDouble();
  }

  OrganizationAccount copyWith({
    String? id,
    String? name,
    String? slug,
    String? ownerEmail,
    AccountPlan? plan,
    AccountStatus? status,
    int? activeSeats,
    int? monthlyEventsUsed,
    String? region,
    DateTime? createdAt,
  }) {
    return OrganizationAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      slug: slug ?? this.slug,
      ownerEmail: ownerEmail ?? this.ownerEmail,
      plan: plan ?? this.plan,
      status: status ?? this.status,
      activeSeats: activeSeats ?? this.activeSeats,
      monthlyEventsUsed: monthlyEventsUsed ?? this.monthlyEventsUsed,
      region: region ?? this.region,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

