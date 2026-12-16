import '../../domain/models/organization_account.dart';
import 'core_django_client.dart';

/// Contract for tenant/organization account API operations.
abstract class AccountsService {
  Future<List<OrganizationAccount>> fetchAccounts();

  Future<OrganizationAccount> createAccount({
    required String name,
    required String ownerEmail,
    required AccountPlan plan,
    required String region,
  });

  Future<OrganizationAccount> updateAccountStatus({
    required String accountId,
    required AccountStatus status,
  });
}

/// Accounts service backed by `core_django` `/api/clients/`.
class DjangoAccountsService implements AccountsService {
  DjangoAccountsService({required CoreDjangoClient client}) : _client = client;

  final CoreDjangoClient _client;

  @override
  Future<List<OrganizationAccount>> fetchAccounts() async {
    if (!_client.isAuthenticated) return const [];
    final resp = await _client.getClients();
    return resp.items.map(_mapClientToAccount).toList();
  }

  @override
  Future<OrganizationAccount> createAccount({
    required String name,
    required String ownerEmail,
    required AccountPlan plan,
    required String region,
  }) async {
    final code = name
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final agencies = await _client.getAgencies();
    final agencyId = agencies.items.isNotEmpty
        ? (agencies.items.first['id'] as int)
        : 1;
    final created = await _client.createClient(
      name: name,
      code: code.isEmpty ? 'CLI-NEW' : code,
      agencyId: agencyId,
    );
    return _mapClientToAccount(created);
  }

  @override
  Future<OrganizationAccount> updateAccountStatus({
    required String accountId,
    required AccountStatus status,
  }) async {
    final id = int.tryParse(accountId);
    if (id != null) {
      final updated = await _client.updateClient(id, {
        'is_active': status == AccountStatus.active,
      });
      return _mapClientToAccount(updated);
    }
    throw ArgumentError('ID de cliente inválido: $accountId');
  }

  OrganizationAccount _mapClientToAccount(Map<String, Object?> item) {
    final active = item['is_active'] != false;
    final agencyName = (item['agency_name'] as String?) ?? 'Sem agência';
    final countryName = (item['country_name'] as String?) ?? 'Global';
    return OrganizationAccount(
      id: '${item['id']}',
      name: '${item['name'] ?? ''}',
      slug: '${item['code'] ?? ''}',
      ownerEmail: agencyName,
      plan: AccountPlan.enterprise,
      status: active ? AccountStatus.active : AccountStatus.suspended,
      activeSeats: 1,
      monthlyEventsUsed: 0,
      region: countryName,
      createdAt: DateTime.tryParse('${item['created_at'] ?? ''}') ??
          DateTime.now(),
    );
  }
}

/// In-memory fake implementation with realistic analytical SaaS accounts.
class FakeAccountsService implements AccountsService {
  FakeAccountsService({this.networkDelay = const Duration(milliseconds: 220)});

  final Duration networkDelay;

  final List<OrganizationAccount> _accounts = [
    OrganizationAccount(
      id: 'acc_01',
      name: 'Varejo Brasil Digital',
      slug: 'varejo-brasil',
      ownerEmail: 'marina.alencar@varejobr.com.br',
      plan: AccountPlan.enterprise,
      status: AccountStatus.active,
      activeSeats: 48,
      monthlyEventsUsed: 6420000,
      region: 'southamerica-east1',
      createdAt: DateTime(2025, 3, 14),
    ),
    OrganizationAccount(
      id: 'acc_02',
      name: 'FinPulse Pagamentos',
      slug: 'finpulse-pay',
      ownerEmail: 'rafael.costa@finpulse.io',
      plan: AccountPlan.growth,
      status: AccountStatus.active,
      activeSeats: 19,
      monthlyEventsUsed: 785000,
      region: 'us-east1',
      createdAt: DateTime(2025, 8, 2),
    ),
    OrganizationAccount(
      id: 'acc_03',
      name: 'EduTech Academy',
      slug: 'edutech-academy',
      ownerEmail: 'camila.nunes@edutech.edu',
      plan: AccountPlan.growth,
      status: AccountStatus.trial,
      activeSeats: 8,
      monthlyEventsUsed: 245000,
      region: 'southamerica-east1',
      createdAt: DateTime(2026, 1, 19),
    ),
    OrganizationAccount(
      id: 'acc_04',
      name: 'LogiTrack Frota',
      slug: 'logitrack-frota',
      ownerEmail: 'tiago.mendes@logitrack.com',
      plan: AccountPlan.starter,
      status: AccountStatus.suspended,
      activeSeats: 4,
      monthlyEventsUsed: 98000,
      region: 'europe-west1',
      createdAt: DateTime(2025, 11, 5),
    ),
  ];

  @override
  Future<List<OrganizationAccount>> fetchAccounts() async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }
    return List<OrganizationAccount>.unmodifiable(_accounts);
  }

  @override
  Future<OrganizationAccount> createAccount({
    required String name,
    required String ownerEmail,
    required AccountPlan plan,
    required String region,
  }) async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }
    final slug = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final created = OrganizationAccount(
      id: 'acc_${(_accounts.length + 1).toString().padLeft(2, '0')}',
      name: name.trim(),
      slug: slug.isEmpty ? 'conta-${_accounts.length + 1}' : slug,
      ownerEmail: ownerEmail.trim().toLowerCase(),
      plan: plan,
      status: AccountStatus.trial,
      activeSeats: 1,
      monthlyEventsUsed: 0,
      region: region,
      createdAt: DateTime.now(),
    );
    _accounts.insert(0, created);
    return created;
  }

  @override
  Future<OrganizationAccount> updateAccountStatus({
    required String accountId,
    required AccountStatus status,
  }) async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }
    final index = _accounts.indexWhere((a) => a.id == accountId);
    if (index == -1) {
      throw StateError('Conta não encontrada: $accountId');
    }
    final updated = _accounts[index].copyWith(status: status);
    _accounts[index] = updated;
    return updated;
  }
}

