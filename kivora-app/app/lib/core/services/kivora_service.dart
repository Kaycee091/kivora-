import 'dart:async';
import 'chat_service.dart';
import 'direct_message_service.dart';
import 'profile_service.dart';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_details.dart';
import 'auth_service.dart';
import 'branch_data_service.dart';
import 'storage_service.dart';
import 'verification_session_service.dart';

enum FieldType {
  text,
  longText,
  phone,
  email,
  date,
  photo,
}

class IdFormFieldModel {
  final String id;
  String label;
  FieldType type;
  bool isRequired;
  bool isEnabled;
  int order;

  IdFormFieldModel({
    required this.id,
    required this.label,
    required this.type,
    this.isRequired = true,
    this.isEnabled = true,
    required this.order,
  });

  IdFormFieldModel copyWith({
    String? label,
    FieldType? type,
    bool? isRequired,
    bool? isEnabled,
    int? order,
  }) {
    return IdFormFieldModel(
      id: id,
      label: label ?? this.label,
      type: type ?? this.type,
      isRequired: isRequired ?? this.isRequired,
      isEnabled: isEnabled ?? this.isEnabled,
      order: order ?? this.order,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'type': type.name,
        'isRequired': isRequired,
        'isEnabled': isEnabled,
        'order': order,
      };

  factory IdFormFieldModel.fromJson(Map<String, dynamic> json) => IdFormFieldModel(
        id: json['id'] as String,
        label: json['label'] as String,
        type: FieldType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => FieldType.text,
        ),
        isRequired: json['isRequired'] as bool? ?? true,
        isEnabled: json['isEnabled'] as bool? ?? true,
        order: json['order'] as int? ?? 0,
      );
}

class BranchModel {
  final String id;
  final String name;
  final String organizationType;
  final String address;
  final String contactPhone;
  final String contactEmail;
  final String description;
  final String inviteCode;
  final bool isActive;
  final String managerId;
  final double? latitude;
  final double? longitude;
  final int geofenceRadiusMeters;

  BranchModel({
    required this.id,
    required this.name,
    required this.organizationType,
    required this.address,
    required this.contactPhone,
    this.contactEmail = '',
    this.description = '',
    required this.inviteCode,
    this.isActive = true,
    this.managerId = 'mgr-001',
    this.latitude,
    this.longitude,
    this.geofenceRadiusMeters = 100,
  });

  bool get hasGeofence => latitude != null && longitude != null;

  BranchModel copyWith({
    String? name,
    String? organizationType,
    String? address,
    String? contactPhone,
    String? contactEmail,
    String? description,
    String? inviteCode,
    bool? isActive,
    double? latitude,
    double? longitude,
    int? geofenceRadiusMeters,
  }) {
    return BranchModel(
      id: id,
      name: name ?? this.name,
      organizationType: organizationType ?? this.organizationType,
      address: address ?? this.address,
      contactPhone: contactPhone ?? this.contactPhone,
      contactEmail: contactEmail ?? this.contactEmail,
      description: description ?? this.description,
      inviteCode: inviteCode ?? this.inviteCode,
      isActive: isActive ?? this.isActive,
      managerId: managerId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      geofenceRadiusMeters: geofenceRadiusMeters ?? this.geofenceRadiusMeters,
    );
  }

  factory BranchModel.fromJson(Map<String, dynamic> json) {
    return BranchModel(
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      geofenceRadiusMeters:
          (json['geofence_radius_meters'] as num?)?.toInt() ?? (json['geofenceRadiusMeters'] as num?)?.toInt() ?? 100,
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      organizationType: json['organization_type'] as String? ?? json['organizationType'] as String? ?? 'School',
      address: json['address'] as String? ?? '',
      contactPhone: json['contact_phone'] as String? ?? json['contactPhone'] as String? ?? '',
      contactEmail: json['contact_email'] as String? ?? json['contactEmail'] as String? ?? '',
      description: json['description'] as String? ?? '',
      inviteCode: json['branch_code'] as String? ?? json['inviteCode'] as String? ?? '',
      isActive: json['is_active'] as bool? ?? true,
      managerId: json['created_by'] as String? ?? json['managerId'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'organizationType': organizationType,
        'address': address,
        'contactPhone': contactPhone,
        'contactEmail': contactEmail,
        'description': description,
        'inviteCode': inviteCode,
        'isActive': isActive,
        'managerId': managerId,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'geofenceRadiusMeters': geofenceRadiusMeters,
      };
}

enum InviteCodeStatus {
  valid,
  invalid,
  expired,
  revoked,
  exhausted,
  wrongBranch,
  disallowedRole,
  connectionError,
}

class BranchInviteCodeModel {
  final String id;
  final String branchId;
  final String code;
  final String? createdBy;
  final List<String> allowedRoles;
  final int? maxUses;
  final int usedCount;
  final DateTime? expiresAt;
  final bool isRevoked;
  final DateTime? createdAt;

  BranchInviteCodeModel({
    required this.id,
    required this.branchId,
    required this.code,
    this.createdBy,
    this.allowedRoles = const ['member'],
    this.maxUses = 50,
    this.usedCount = 0,
    this.expiresAt,
    this.isRevoked = false,
    this.createdAt,
  });

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);
  bool get isExhausted => maxUses != null && usedCount >= maxUses!;
  bool get isActive => !isRevoked && !isExpired && !isExhausted;

  String get statusDisplay {
    if (isRevoked) return 'Revoked';
    if (isExpired) return 'Expired';
    if (isExhausted) return 'Exhausted';
    return 'Active';
  }

  factory BranchInviteCodeModel.fromJson(Map<String, dynamic> json) {
    DateTime? exp;
    if (json['expires_at'] != null) {
      exp = DateTime.tryParse(json['expires_at'].toString())?.toLocal();
    }
    DateTime? created;
    if (json['created_at'] != null) {
      created = DateTime.tryParse(json['created_at'].toString())?.toLocal();
    }
    List<String> roles = ['member'];
    if (json['allowed_roles'] is List) {
      roles = (json['allowed_roles'] as List).map((e) => e.toString()).toList();
    }

    return BranchInviteCodeModel(
      id: json['id'] as String? ?? '',
      branchId: json['branch_id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      createdBy: json['created_by'] as String?,
      allowedRoles: roles,
      maxUses: json['max_uses'] as int?,
      usedCount: json['used_count'] as int? ?? 0,
      expiresAt: exp,
      isRevoked: json['is_revoked'] as bool? ?? false,
      createdAt: created,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'branch_id': branchId,
        'code': code,
        'created_by': createdBy,
        'allowed_roles': allowedRoles,
        'max_uses': maxUses,
        'used_count': usedCount,
        'expires_at': expiresAt?.toIso8601String(),
        'is_revoked': isRevoked,
        'created_at': createdAt?.toIso8601String(),
      };

  BranchInviteCodeModel copyWith({
    String? id,
    String? branchId,
    String? code,
    String? createdBy,
    List<String>? allowedRoles,
    int? maxUses,
    bool clearMaxUses = false,
    int? usedCount,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
    bool? isRevoked,
    DateTime? createdAt,
  }) {
    return BranchInviteCodeModel(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      code: code ?? this.code,
      createdBy: createdBy ?? this.createdBy,
      allowedRoles: allowedRoles ?? this.allowedRoles,
      maxUses: clearMaxUses ? null : (maxUses ?? this.maxUses),
      usedCount: usedCount ?? this.usedCount,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      isRevoked: isRevoked ?? this.isRevoked,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class InviteValidationResult {
  final bool isValid;
  final BranchModel? branch;
  final String? inviteCodeId;
  final String code;
  final InviteCodeStatus status;
  final String? errorMessage;

  const InviteValidationResult({
    required this.isValid,
    this.branch,
    this.inviteCodeId,
    required this.code,
    required this.status,
    this.errorMessage,
  });
}

class BranchDraftModel {
  final String draftId;
  String name;
  String organizationType;
  String address;
  String contactPhone;
  String description;
  String adminName;
  String adminEmail;
  String adminPhone;
  String adminRole;

  BranchDraftModel({
    required this.draftId,
    this.name = '',
    this.organizationType = 'School',
    this.address = '',
    this.contactPhone = '',
    this.description = '',
    this.adminName = '',
    this.adminEmail = '',
    this.adminPhone = '',
    this.adminRole = 'Branch Manager',
  });

  Map<String, dynamic> toJson() => {
        'draftId': draftId,
        'name': name,
        'organizationType': organizationType,
        'address': address,
        'contactPhone': contactPhone,
        'description': description,
        'adminName': adminName,
        'adminEmail': adminEmail,
        'adminPhone': adminPhone,
        'adminRole': adminRole,
      };

  factory BranchDraftModel.fromJson(Map<String, dynamic> json) => BranchDraftModel(
        draftId: json['draftId'] as String? ?? 'draft-${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] as String? ?? '',
        organizationType: json['organizationType'] as String? ?? 'School',
        address: json['address'] as String? ?? '',
        contactPhone: json['contactPhone'] as String? ?? '',
        description: json['description'] as String? ?? '',
        adminName: json['adminName'] as String? ?? '',
        adminEmail: json['adminEmail'] as String? ?? '',
        adminPhone: json['adminPhone'] as String? ?? '',
        adminRole: json['adminRole'] as String? ?? 'Branch Manager',
      );
}

class MembershipApplicationModel {
  final String id;
  final String userId;
  final String userName;
  final String userEmail;
  final String branchId;
  final String branchName;
  final String inviteCode;
  final String? inviteCodeId;
  final Map<String, dynamic> submittedData;
  final bool photoAttached;
  final String? photoUrl;
  String status; // 'pending', 'approved', 'rejected'
  final DateTime submittedAt;
  DateTime? reviewedAt;
  String? reviewerNotes;

  MembershipApplicationModel({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userEmail,
    required this.branchId,
    required this.branchName,
    required this.inviteCode,
    this.inviteCodeId,
    required this.submittedData,
    this.photoAttached = false,
    this.photoUrl,
    this.status = 'pending',
    required this.submittedAt,
    this.reviewedAt,
    this.reviewerNotes,
  });
}

class AttendanceRecordModel {
  final String id;
  final String memberId;
  final String memberName;
  final String memberEmail;
  final String branchId;
  final DateTime signInTime;
  final String verificationMethod;
  final DateTime? signOutTime;

  /// 'present' | 'late' | 'absent' | 'excused' (server-assigned in LIVE mode)
  final String status;

  /// 'passed' | 'failed' | 'needs_review'
  final String verificationStatus;

  AttendanceRecordModel({
    required this.id,
    required this.memberId,
    required this.memberName,
    required this.memberEmail,
    required this.branchId,
    required this.signInTime,
    required this.verificationMethod,
    this.signOutTime,
    this.status = 'present',
    this.verificationStatus = 'passed',
  });
}

class MemberProfileModel {
  final String memberId;
  final String name;
  final String email;
  final String phone;
  final String branchId;
  final String branchName;
  final String role;
  String status; // 'Active', 'Pending', 'Rejected'
  final bool photoAttached;
  final Map<String, dynamic> submittedFields;
  final DateTime joinedAt;

  MemberProfileModel({
    required this.memberId,
    required this.name,
    required this.email,
    required this.phone,
    required this.branchId,
    required this.branchName,
    this.role = 'Student',
    this.status = 'Active',
    this.photoAttached = true,
    required this.submittedFields,
    required this.joinedAt,
  });
}

/// Standard RFC 4122 v4 UUID generator (pure Dart, zero external plugin dependencies)
String generateUuidV4() {
  final random = Random.secure();
  final values = List<int>.generate(16, (i) => random.nextInt(256));
  values[6] = (values[6] & 0x0f) | 0x40; // Version 4
  values[8] = (values[8] & 0x3f) | 0x80; // Variant 10
  return '${values.sublist(0, 4).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}-'
      '${values.sublist(4, 6).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}-'
      '${values.sublist(6, 8).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}-'
      '${values.sublist(8, 10).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}-'
      '${values.sublist(10, 16).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}

/// Test-only sign-in for the in-memory store: returns the route the account opens.
typedef OfflineSignIn = String Function(String email, {required bool managerPortal});

class KivoraService extends ChangeNotifier {
  static final KivoraService _instance = KivoraService._internal();

  /// Set only by tests (test/support/offline_fixtures.dart). In the app it stays null
  /// and every sign-in goes to Supabase.
  static OfflineSignIn? offlineSignIn;

  /// Set only by tests: fills the in-memory store with sample data. The app ships none.
  @visibleForTesting
  static void Function(KivoraService service)? offlineFixtures;
  factory KivoraService() => _instance;

  KivoraService._internal() {
    AuthService().registerSignOutHandler(() => clearSession());
    if (AuthService().isDemoMode) {
      initializeDemoMode();
    } else {
      initializeLiveMode();
    }
  }

  // Active branches
  final List<BranchModel> _branches = [];
  List<BranchModel> get branches => List.unmodifiable(_branches);

  // In-progress branch wizard draft
  BranchDraftModel? _branchDraft;
  BranchDraftModel? get branchDraft => _branchDraft;

  // Last successfully created branch in this session (idempotency token)
  BranchModel? _lastCreatedBranch;
  BranchModel? get lastCreatedBranch => _lastCreatedBranch;

  // Per-branch form configurations: branchId -> List<IdFormFieldModel>
  final Map<String, List<IdFormFieldModel>> _idFormConfigs = {};

  // Membership applications
  final List<MembershipApplicationModel> _applications = [];
  List<MembershipApplicationModel> get applications => List.unmodifiable(_applications);

  // Branch invite codes
  final List<BranchInviteCodeModel> _inviteCodes = [];
  List<BranchInviteCodeModel> get inviteCodes => List.unmodifiable(_inviteCodes);

  // Attendance sign-in records
  final List<AttendanceRecordModel> _attendanceRecords = [];
  List<AttendanceRecordModel> get attendanceRecords => List.unmodifiable(_attendanceRecords);

  // Member profiles
  final Map<String, MemberProfileModel> _members = {};
  List<MemberProfileModel> get members => _members.values.toList();

  // Current session/user state
  String _currentUserId = 'usr-current';
  String _currentUserEmail = '';
  String _currentUserName = '';
  String _currentRole = 'guest'; // 'guest', 'member', 'manager', 'admin'
  String? _currentBranchId;
  MembershipApplicationModel? _currentApplication;

  bool _isAuthenticated = false;
  bool _isEmailVerified = true;
  String _membershipStatus = 'none'; // 'none', 'pending', 'approved', 'rejected'
  bool _isAuthLoading = false;
  String? _lastError;

  bool get isAuthenticated => _isAuthenticated || _currentUserEmail.isNotEmpty;
  bool get isEmailVerified => _isEmailVerified;
  String get membershipStatus => _membershipStatus;

  /// Set when membershipStatus is 'removed' (left the branch or removed by
  /// an admin): the branch the person was a member of, for the message.
  String? _removedBranchName;
  String? get removedBranchName => _removedBranchName;

  /// Demo mode: this device's membership requests, oldest first.
  final List<MembershipRequestRecord> _demoRequests = [];
  bool get isAuthLoading => _isAuthLoading;
  String? get lastError => _lastError;

  void clearLastError() => _lastError = null;

  /// Returns true if the given role string represents an authorized management role
  /// (branch_manager, branch_admin, web_admin, manager, admin).
  static bool isManagementRole(String? role) {
    if (role == null) return false;
    final r = role.toLowerCase().trim();
    return r == 'branch_manager' || r == 'branch_admin' || r == 'web_admin' || r == 'manager' || r == 'admin';
  }

  /// Whether the currently signed-in user holds a management role.
  bool get isManagerOrAdmin => isManagementRole(_currentRole);

  void setAuthLoading(bool loading) {
    _isAuthLoading = loading;
    notifyListeners();
  }

  String get currentUserId => _currentUserId;
  String get currentUserEmail => _currentUserEmail;
  String get currentUserName => _currentUserName;
  String get currentRole => _currentRole;
  String? get currentBranchId => _currentBranchId;
  MembershipApplicationModel? get currentApplication => _currentApplication;

  void setCurrentBranchId(String? branchId) {
    _currentBranchId = branchId;
    notifyListeners();
  }

  // --- Explicit Mode Initialization ---

  /// Initializes LIVE mode with zero mock branches, zero mock applications, and zero mock users.
  void initializeLiveMode() {
    _branches.clear();
    _inviteCodes.clear();
    _idFormConfigs.clear();
    _applications.clear();
    _attendanceRecords.clear();
    _members.clear();
    _currentBranchId = null;
    _lastCreatedBranch = null;
    notifyListeners();
  }

  /// Initializes the in-memory store used when there is no Supabase backend (tests only).
  /// The app ships no sample data: only a test fixture can fill the store.
  void initializeDemoMode() {
    _branches.clear();
    _inviteCodes.clear();
    _idFormConfigs.clear();
    _applications.clear();
    _attendanceRecords.clear();
    _members.clear();
    _lastCreatedBranch = null;
    offlineFixtures?.call(this);
    notifyListeners();
  }

  /// Adds test fixture data to the in-memory store.
  @visibleForTesting
  void loadOfflineFixtures({
    List<BranchModel> branches = const [],
    List<BranchInviteCodeModel> inviteCodes = const [],
    Map<String, List<IdFormFieldModel>> idFormConfigs = const {},
    Map<String, MemberProfileModel> members = const {},
    List<AttendanceRecordModel> attendanceRecords = const [],
    List<MembershipApplicationModel> applications = const [],
  }) {
    _branches.addAll(branches);
    _inviteCodes.addAll(inviteCodes);
    _idFormConfigs.addAll(idFormConfigs);
    _members.addAll(members);
    _attendanceRecords.addAll(attendanceRecords);
    _applications.addAll(applications);
  }

  void resetToDefaults() {
    _branches.clear();
    _idFormConfigs.clear();
    _applications.clear();
    _attendanceRecords.clear();
    _members.clear();
    _demoRequests.clear();
    _branchDraft = null;
    _lastCreatedBranch = null;
    BranchDataService().resetDemoData();
    clearSession();
    if (AuthService().isDemoMode) {
      initializeDemoMode();
    } else {
      initializeLiveMode();
    }
  }

  // --- Session & State Restoration ---

  Future<void> restorePersistedState() async {
    _isAuthLoading = true;
    try {
      final draftJson = await StorageService().getBranchDraft();
      if (draftJson != null) {
        _branchDraft = BranchDraftModel.fromJson(draftJson);
      }

      if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
        final user = Supabase.instance.client.auth.currentUser ?? AuthService().currentSupabaseUser;
        if (user == null) {
          // Do not trust stale local storage session when Supabase has no active user.
          clearSession();
        } else {
          await resolveLiveUserState();
        }
      } else {
        final session = await StorageService().getSession();
        if (session['branchId'] != null && session['branchId']!.isNotEmpty) {
          _currentBranchId = session['branchId'];
        }
        if (session['email'] != null && session['email']!.isNotEmpty) {
          _currentUserEmail = session['email']!;
          _currentUserName = session['name'] ?? '';
          _currentRole = session['role'] ?? 'guest';
          _membershipStatus = session['membershipStatus'] ?? 'none';
          _isAuthenticated = true;
        }
        if (AuthService().isLiveMode && _currentBranchId != null) {
          try {
            await fetchBranch(_currentBranchId!);
          } catch (_) {}
        }
      }
    } finally {
      _isAuthLoading = false;
      notifyListeners();
    }
  }

  /// Resolves the authenticated user's role, branch assignment, and membership status
  /// directly from live database tables (user_branch_assignments, branches, profiles, branch_membership_requests).
  /// Recognizes branch_manager, branch_admin, and web_admin as management roles.
  /// Never hardcodes emails, credentials, or test values.
  Future<void> resolveLiveUserState() async {
    if (!AuthService().isLiveMode || !AuthService().checkSupabaseReady()) return;

    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    final userId = user?.id ?? AuthService().currentSupabaseUser?.id;
    if (userId == null) {
      return;
    }

    _currentUserId = userId;
    _currentUserEmail = user?.email ?? AuthService().currentSupabaseUser?.email ?? _currentUserEmail;
    _isAuthenticated = true;
    _isEmailVerified = user?.emailConfirmedAt != null || (AuthService().currentSupabaseUser?.emailConfirmedAt != null);

    // 1. Fetch user profile for full name (non-blocking for role assignment)
    try {
      final profile = await client.from('profiles').select('full_name').eq('id', userId).maybeSingle();
      if (profile != null) {
        _currentUserName = (profile['full_name'] as String?)?.trim() ?? '';
        if (_currentUserName.isEmpty) {
          _currentUserName = _currentUserEmail.split('@').first;
        }
      } else {
        _currentUserName = _currentUserEmail.split('@').first;
      }
    } catch (e) {
      debugPrint('[Kivora] Profile fetch notice: $e');
      if (_currentUserName.isEmpty) {
        _currentUserName = _currentUserEmail.split('@').first;
      }
    }

    // 2. Query active branch assignments using authenticated user ID
    // Explicitly recognizes branch_manager, branch_admin, web_admin as management roles
    final List<dynamic> assignmentRes;
    try {
      assignmentRes = await client
          .from('user_branch_assignments')
          .select('branch_id, role, is_active')
          .eq('user_id', userId)
          .eq('is_active', true)
          .order('created_at', ascending: false);
    } catch (e) {
      debugPrint('[Kivora] Error querying user_branch_assignments: $e');
      _lastError = 'Failed to load branch assignments: $e';
      // DO NOT silently overwrite user role to unassigned member on query failure!
      rethrow;
    }

    if (assignmentRes.isNotEmpty) {
      _removedBranchName = null;
      // Find management assignment first (branch_manager, branch_admin, web_admin)
      final mgmt = assignmentRes.cast<Map<String, dynamic>?>().firstWhere(
            (a) => isManagementRole(a?['role'] as String?),
            orElse: () => null,
          );

      final selected = mgmt ?? (assignmentRes.first as Map<String, dynamic>);
      final assignedRole = selected['role'] as String? ?? 'member';
      final branchId = selected['branch_id'] as String;

      _currentBranchId = branchId;
      _membershipStatus = 'approved';

      if (isManagementRole(assignedRole)) {
        _currentRole = 'manager';
      } else {
        _currentRole = 'member';
      }

      try {
        await fetchBranch(branchId);
      } catch (e) {
        debugPrint('[Kivora] fetchBranch notice: $e');
      }

      await _persistCurrentSession();
      notifyListeners();
      return;
    }

    // 3. Check branch_membership_requests for pending or rejected status.
    // (Branch creators always have a manager assignment, created atomically by
    // the create_branch RPC, so they are handled in step 2.)
    try {
      final req = await client
          .from('branch_membership_requests')
          .select('branch_id, status, requested_role')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      if (req != null) {
        final status = req['status'] as String? ?? 'none';
        final reqBranch = req['branch_id'] as String?;
        _membershipStatus = status;
        _currentBranchId = reqBranch;

        if (status == 'approved') {
          // Approved earlier, but there is no active membership now (step 2
          // found none): the person left or was removed. Branch screens must
          // not open; the router shows "You are no longer a member".
          _removedBranchName = await _branchNameFor(reqBranch);
          _membershipStatus = 'removed';
          _currentBranchId = null;
          _currentRole = 'guest';
        } else if (status == 'cancelled') {
          _membershipStatus = 'none';
          _currentBranchId = null;
          _currentRole = 'guest';
        } else {
          _currentRole = 'guest';
        }

        await _persistCurrentSession();
        notifyListeners();
        return;
      }
    } catch (e) {
      debugPrint('[Kivora] Membership request fetch notice: $e');
    }

    // 4. True unassigned member (query succeeded, confirmed 0 assignments, no requests)
    _currentRole = 'member';
    _currentBranchId = null;
    _membershipStatus = 'none';
    await _persistCurrentSession();
    notifyListeners();
  }

  Future<String?> _branchNameFor(String? branchId) async {
    if (branchId == null) return null;
    final cached = getBranchById(branchId)?.name;
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final rows = await Supabase.instance.client.rpc('my_membership_requests') as List;
      for (final r in rows) {
        if (r['branch_id'] == branchId && r['branch_name'] is String) return r['branch_name'] as String;
      }
    } catch (_) {}
    return null;
  }

  /// My membership requests, newest first, across branches: pending,
  /// approved, not approved, more information needed and cancelled.
  Future<List<MembershipRequestRecord>> fetchMyMembershipRequests() async {
    if (!AuthService().isLiveMode) return _demoRequests.reversed.toList();
    final client = Supabase.instance.client;
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];
    try {
      final rows = await client.rpc('my_membership_requests') as List;
      return rows.map((r) => MembershipRequestRecord.fromRow(Map<String, dynamic>.from(r as Map))).toList();
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202' && e.code != '42883') rethrow;
      // Database without migration 00020: read my own requests directly.
      final rows = await client
          .from('branch_membership_requests')
          .select('id, branch_id, status, decision_reason, created_at, reviewed_at')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(200);
      return rows
          .map((r) => MembershipRequestRecord.fromRow(
              {...r, 'branch_name': getBranchById(r['branch_id'] as String? ?? '')?.name}))
          .toList();
    }
  }

  /// Withdraws my pending request.
  Future<void> cancelMembershipRequest(String requestId) async {
    if (!AuthService().isLiveMode) {
      final i = _demoRequests.indexWhere((r) => r.id == requestId && r.isOpen);
      if (i == -1) throw StateError('This request can no longer be cancelled.');
      _demoRequests[i] = _demoRequests[i].copyWith(status: 'cancelled', decidedAt: DateTime.now());
      if (_currentApplication?.id == requestId && _membershipStatus != 'approved') {
        _membershipStatus = 'none';
        _currentBranchId = null;
        _currentRole = 'guest';
      }
      notifyListeners();
      return;
    }
    try {
      await Supabase.instance.client.rpc('cancel_membership_request', params: {'p_request_id': requestId});
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw StateError('Cancelling a request needs the latest Kivora database update.');
      }
      throw StateError(e.message);
    }
    await resolveLiveUserState();
  }

  /// Leaves my current branch. Membership and the branch's roles end
  /// straight away; my history stays. Branch admins cannot leave.
  Future<void> leaveCurrentBranch() async {
    final branchId = _currentBranchId;
    if (branchId == null || _membershipStatus != 'approved') {
      throw StateError('You are not a member of a branch.');
    }
    if (isManagerOrAdmin) throw StateError('Branch admins cannot leave their own branch.');
    final name = getBranchById(branchId)?.name;
    if (!AuthService().isLiveMode) {
      _members.removeWhere((_, m) => m.branchId == branchId && m.email.toLowerCase() == _currentUserEmail.toLowerCase());
      _markRemoved(name);
      return;
    }
    try {
      await Supabase.instance.client.rpc('leave_branch', params: {'p_branch_id': branchId});
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw StateError('Leaving a branch needs the latest Kivora database update.');
      }
      throw StateError(e.message);
    }
    await resolveLiveUserState();
    if (_membershipStatus == 'removed') _removedBranchName ??= name;
  }

  /// Branch admin: makes [newAdminUserId] (an active member) the admin of the
  /// current branch, then leaves it. The database refuses anyone but the
  /// branch's own admin and keeps the branch managed at every moment.
  Future<void> handOverAndLeave(String newAdminUserId) async {
    final branchId = _currentBranchId;
    if (branchId == null || _membershipStatus != 'approved') {
      throw StateError('You are not a member of a branch.');
    }
    if (!isManagerOrAdmin) throw StateError('Only the branch admin can hand the branch over.');
    final name = getBranchById(branchId)?.name;
    if (!AuthService().isLiveMode) {
      final target = _members[newAdminUserId];
      if (target == null || target.branchId != branchId || target.status != 'Active') {
        throw StateError('Choose an active member of this branch.');
      }
      _markRemoved(name);
      return;
    }
    final db = Supabase.instance.client;
    try {
      await db.rpc('hand_over_branch', params: {'p_branch_id': branchId, 'p_new_admin': newAdminUserId});
      await db.rpc('leave_branch', params: {'p_branch_id': branchId});
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw StateError('Handing over a branch needs the latest Kivora database update.');
      }
      throw StateError(e.message);
    }
    await resolveLiveUserState();
    if (_membershipStatus == 'removed') _removedBranchName ??= name;
  }

  void _markRemoved(String? branchName) {
    _removedBranchName = branchName;
    _membershipStatus = 'removed';
    _currentRole = 'guest';
    _currentBranchId = null;
    notifyListeners();
  }

  /// Test hook: an admin removed me (demo mode).
  @visibleForTesting
  void simulateRemovedFromBranch() => _markRemoved(getBranchById(_currentBranchId ?? '')?.name);

  Future<void> _persistCurrentSession() async {
    await StorageService().saveSession(
      branchId: _currentBranchId,
      email: _currentUserEmail,
      name: _currentUserName,
      role: _currentRole,
      membershipStatus: _membershipStatus,
    );
  }

  void setEmailVerified(bool verified) {
    _isEmailVerified = verified;
    notifyListeners();
  }

  void setMembershipStatus(String status) {
    _membershipStatus = status;
    StorageService().saveSession(
      membershipStatus: status,
    );
    notifyListeners();
  }

  void setCurrentUser({
    required String email,
    required String name,
    required String role,
    String? branchId,
    bool isEmailVerified = true,
  }) {
    _isAuthenticated = true;
    _isEmailVerified = isEmailVerified;
    _currentUserEmail = email;
    final liveUserId = AuthService().isLiveMode && AuthService().checkSupabaseReady()
        ? Supabase.instance.client.auth.currentUser?.id
        : null;
    _currentUserId = liveUserId ?? (email.isNotEmpty ? email : 'usr-current');
    _currentUserName = name;
    _currentRole = role;
    _currentBranchId = branchId;
    _isAuthLoading = false;
    _currentApplication = _applications.cast<MembershipApplicationModel?>().firstWhere(
          (app) => app?.userEmail.toLowerCase() == email.toLowerCase(),
          orElse: () => null,
        );

    if (_currentApplication != null) {
      _membershipStatus = _currentApplication!.status;
    } else if (isManagementRole(role)) {
      _membershipStatus = 'approved';
    } else if (role == 'member') {
      _membershipStatus = branchId != null ? 'approved' : 'none';
    } else {
      _membershipStatus = 'none';
    }

    StorageService().saveSession(
      email: email,
      name: name,
      role: role,
      branchId: branchId,
      membershipStatus: _membershipStatus,
    );

    notifyListeners();
  }

  void clearSession() {
    _isAuthenticated = false;
    _currentUserEmail = '';
    _currentUserName = '';
    _currentRole = 'guest';
    _currentBranchId = null;
    _currentApplication = null;
    _isEmailVerified = false;
    _membershipStatus = 'none';
    _removedBranchName = null;
    StorageService().clearSession();
    // Nothing from the previous account may show to the next one.
    unawaited(ChatService().close());
    unawaited(DirectMessageService().clearForSignOut());
    ProfileService().clear();
    notifyListeners();
  }

  // --- Branch Wizard Draft Management ---

  void updateBranchDraftDetails({
    required String name,
    required String organizationType,
    required String address,
    String? contactPhone,
    String? description,
  }) {
    _branchDraft ??= BranchDraftModel(
      draftId: 'draft-${DateTime.now().millisecondsSinceEpoch}',
    );
    _branchDraft!.name = name;
    _branchDraft!.organizationType = organizationType;
    _branchDraft!.address = address;
    _branchDraft!.contactPhone = contactPhone ?? '';
    _branchDraft!.description = description ?? '';

    StorageService().saveBranchDraft(_branchDraft!.toJson());
  }

  void updateBranchDraftAdmin({
    required String adminName,
    required String adminEmail,
    String? adminPhone,
    String? adminRole,
  }) {
    _branchDraft ??= BranchDraftModel(
      draftId: 'draft-${DateTime.now().millisecondsSinceEpoch}',
    );
    _branchDraft!.adminName = adminName;
    _branchDraft!.adminEmail = adminEmail;
    _branchDraft!.adminPhone = adminPhone ?? '';
    _branchDraft!.adminRole = adminRole ?? 'Branch Manager';

    StorageService().saveBranchDraft(_branchDraft!.toJson());
  }

  void clearBranchDraft() {
    _branchDraft = null;
    StorageService().clearBranchDraft();
    notifyListeners();
  }

  // --- Branch Validation & In-Memory Helpers ---

  BranchModel? get currentBranch => _currentBranchId != null ? getBranchById(_currentBranchId!) : null;

  BranchModel? validateInviteCodeSync(String code) {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) return null;

    // Check in-memory invite codes first
    final icMatch = _inviteCodes.cast<BranchInviteCodeModel?>().firstWhere(
          (ic) => ic != null && ic.code.trim().toUpperCase() == clean,
          orElse: () => null,
        );
    if (icMatch != null) {
      if (!icMatch.isActive) return null;
      return getBranchById(icMatch.branchId);
    }

    // Fallback: check in-memory branches
    return _branches.cast<BranchModel?>().firstWhere(
          (b) => b?.isActive == true && b?.inviteCode.toUpperCase() == clean,
          orElse: () => null,
        );
  }

  /// Comprehensive invite-code validation with precise diagnostic status.
  Future<InviteValidationResult> validateInviteCodeDetailed(
    String code, {
    String? targetBranchId,
  }) async {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty || clean.length < 4) {
      return InviteValidationResult(
        isValid: false,
        code: clean,
        status: InviteCodeStatus.invalid,
        errorMessage: 'Please enter an invitation code (at least 4 characters).',
      );
    }

    // 1. In LIVE mode with Supabase connected: query server-side RPC validator
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      try {
        final client = Supabase.instance.client;

        try {
          final dynamic rpcRes = await client.rpc(
            'validate_branch_invite_code',
            params: {'invite_code': clean},
          );

          if (rpcRes != null && rpcRes is List && rpcRes.isNotEmpty) {
            final row = rpcRes.first as Map<String, dynamic>;
            final bId = row['branch_id'] as String?;
            final bName = row['branch_name'] as String? ?? 'Branch';
            final icId = row['invite_code_id'] as String?;
            final isValid = row['is_valid'] as bool? ?? false;
            final statusStr = row['status'] as String? ?? (isValid ? 'valid' : 'invalid');
            final formFields = row['form_fields'];
            if (bId != null && formFields is List) {
              _idFormConfigs[bId] = formFields
                  .whereType<Map>()
                  .map((f) => IdFormFieldModel.fromJson(Map<String, dynamic>.from(f)))
                  .toList();
            }

            // Verify requested branch ID if specified
            if (targetBranchId != null && bId != null && bId != targetBranchId) {
              return InviteValidationResult(
                isValid: false,
                code: clean,
                inviteCodeId: icId,
                status: InviteCodeStatus.wrongBranch,
                errorMessage: 'This invitation code belongs to a different branch.',
              );
            }

            if (isValid && bId != null) {
              final branch = BranchModel(
                id: bId,
                name: bName,
                organizationType: row['organization_type'] as String? ?? 'Organization',
                address: row['address'] as String? ?? '',
                contactPhone: row['contact_phone'] as String? ?? '',
                contactEmail: row['contact_email'] as String? ?? '',
                description: row['description'] as String? ?? '',
                inviteCode: clean,
                isActive: true,
              );
              _updateOrAddBranch(branch);
              _currentBranchId = bId;
              notifyListeners();

              return InviteValidationResult(
                isValid: true,
                branch: branch,
                inviteCodeId: icId,
                code: clean,
                status: InviteCodeStatus.valid,
              );
            } else {
              InviteCodeStatus codeStatus = InviteCodeStatus.invalid;
              String msg = 'Invalid, inactive, or expired invitation code. Please check with your branch manager.';
              if (statusStr == 'expired') {
                codeStatus = InviteCodeStatus.expired;
                msg = 'This invitation code has expired. Please request a new code from your branch manager.';
              } else if (statusStr == 'revoked') {
                codeStatus = InviteCodeStatus.revoked;
                msg = 'This invitation code has been revoked by the branch manager.';
              } else if (statusStr == 'exhausted') {
                codeStatus = InviteCodeStatus.exhausted;
                msg = 'This invitation code has reached its maximum number of uses.';
              } else if (statusStr == 'invalid_role') {
                codeStatus = InviteCodeStatus.disallowedRole;
                msg = 'This invitation code does not grant member access.';
              }
              return InviteValidationResult(
                isValid: false,
                inviteCodeId: icId,
                code: clean,
                status: codeStatus,
                errorMessage: msg,
              );
            }
          } else {
            return InviteValidationResult(
              isValid: false,
              code: clean,
              status: InviteCodeStatus.invalid,
              errorMessage: 'Invalid invitation code. Please check with your branch manager.',
            );
          }
        } catch (rpcErr) {
          debugPrint('validate_branch_invite_code RPC error: $rpcErr');
          // Never fall through to the demo data below in LIVE mode.
          return InviteValidationResult(
            isValid: false,
            code: clean,
            status: InviteCodeStatus.connectionError,
            errorMessage: 'Could not check the invitation code right now. Please try again.',
          );
        }
      } catch (e) {
        debugPrint('Supabase connection error during invite validation: $e');
        return InviteValidationResult(
          isValid: false,
          code: clean,
          status: InviteCodeStatus.connectionError,
          errorMessage: 'Network or database connection failure. Please try again.',
        );
      }
    }

    // 2. Demo / Memory / In-Memory Mode
    final icMatch = _inviteCodes.cast<BranchInviteCodeModel?>().firstWhere(
          (ic) => ic != null && ic.code.trim().toUpperCase() == clean,
          orElse: () => null,
        );

    if (icMatch == null) {
      // Fallback check in demo branches
      final bMatch = _branches.cast<BranchModel?>().firstWhere(
            (b) => b?.inviteCode.trim().toUpperCase() == clean,
            orElse: () => null,
          );
      if (bMatch != null && bMatch.isActive) {
        return InviteValidationResult(
          isValid: true,
          branch: bMatch,
          inviteCodeId: 'd1f7351c-e218-4000-8437-6f12a17b6550',
          code: clean,
          status: InviteCodeStatus.valid,
        );
      }
      return InviteValidationResult(
        isValid: false,
        code: clean,
        status: InviteCodeStatus.invalid,
        errorMessage: 'Invalid, inactive, or expired invitation code. Please check with your branch manager.',
      );
    }

    // Check specific conditions on the matching invite code
    if (targetBranchId != null && icMatch.branchId != targetBranchId) {
      return InviteValidationResult(
        isValid: false,
        code: clean,
        inviteCodeId: icMatch.id,
        status: InviteCodeStatus.wrongBranch,
        errorMessage: 'This invitation code belongs to a different branch.',
      );
    }

    if (icMatch.isRevoked) {
      return InviteValidationResult(
        isValid: false,
        code: clean,
        inviteCodeId: icMatch.id,
        status: InviteCodeStatus.revoked,
        errorMessage: 'This invitation code has been revoked by the branch manager.',
      );
    }

    if (icMatch.isExpired) {
      return InviteValidationResult(
        isValid: false,
        code: clean,
        inviteCodeId: icMatch.id,
        status: InviteCodeStatus.expired,
        errorMessage: 'This invitation code has expired. Please request a new code from your branch manager.',
      );
    }

    if (icMatch.isExhausted) {
      return InviteValidationResult(
        isValid: false,
        code: clean,
        inviteCodeId: icMatch.id,
        status: InviteCodeStatus.exhausted,
        errorMessage: 'This invitation code has reached its maximum number of uses.',
      );
    }

    if (!icMatch.allowedRoles.contains('member')) {
      return InviteValidationResult(
        isValid: false,
        code: clean,
        inviteCodeId: icMatch.id,
        status: InviteCodeStatus.disallowedRole,
        errorMessage: 'This invitation code does not grant member access.',
      );
    }

    final branch = getBranchById(icMatch.branchId);
    if (branch != null) {
      _currentBranchId = branch.id;
      notifyListeners();
    }

    return InviteValidationResult(
      isValid: true,
      branch: branch,
      inviteCodeId: icMatch.id,
      code: clean,
      status: InviteCodeStatus.valid,
    );
  }

  /// Validates invite code and returns matching BranchModel if valid.
  Future<BranchModel?> validateInviteCode(String code) async {
    final result = await validateInviteCodeDetailed(code);
    return result.isValid ? result.branch : null;
  }

  // --- Branch Manager Invite Code Management Methods ---

  /// Fetches all invite codes for a branch.
  Future<List<BranchInviteCodeModel>> fetchInviteCodesForBranch(String branchId) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      try {
        final client = Supabase.instance.client;
        final res = await client
            .from('branch_invite_codes')
            .select()
            .eq('branch_id', branchId)
            .order('created_at', ascending: false);

        final list = (res as List).map((row) => BranchInviteCodeModel.fromJson(row as Map<String, dynamic>)).toList();
        _inviteCodes.removeWhere((ic) => ic.branchId == branchId);
        _inviteCodes.addAll(list);
        notifyListeners();
        return list;
      } catch (e) {
        debugPrint('[Kivora] fetchInviteCodesForBranch error: $e');
        throw StateError('Could not load invite codes. Check your connection and try again.');
      }
    }
    return _inviteCodes.where((ic) => ic.branchId == branchId).toList();
  }

  /// Gets the current active invite code for a branch.
  Future<BranchInviteCodeModel?> getActiveInviteCodeForBranch(String branchId) async {
    final list = await fetchInviteCodesForBranch(branchId);
    return list.cast<BranchInviteCodeModel?>().firstWhere(
          (ic) => ic != null && ic.isActive,
          orElse: () => list.isNotEmpty ? list.first : null,
        );
  }

  /// Invite codes members can type reliably: 4-32 letters, digits or dashes.
  static final RegExp inviteCodePattern = RegExp(r'^[A-Z0-9][A-Z0-9-]{2,30}[A-Z0-9]$');

  /// Returns a readable problem with [code] (already trimmed and upper-cased), or null if it is valid.
  static String? inviteCodeProblem(String code) {
    if (code.length < 4) return 'Invite code must be at least 4 characters.';
    if (code.length > 32) return 'Invite code must be at most 32 characters.';
    if (!inviteCodePattern.hasMatch(code)) {
      return 'Use only letters, numbers and dashes, starting and ending with a letter or number.';
    }
    return null;
  }

  /// A 3-character code prefix from a branch name (letters and digits only), or KIV.
  static String inviteCodePrefixFor(String? branchName) {
    final clean = (branchName ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return clean.length >= 3 ? clean.substring(0, 3) : 'KIV';
  }

  /// Generates a cryptographically random, human-friendly invitation code.
  static String generateSecureRandomCode({String prefix = 'TV'}) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    final buffer = StringBuffer();
    for (int i = 0; i < 4; i++) {
      buffer.write(chars[rand.nextInt(chars.length)]);
    }
    final numSuffix = (1000 + rand.nextInt(9000)).toString();
    return '$prefix-$numSuffix-${buffer.toString()}';
  }

  /// Whether [code] is free across every branch (case-insensitive), as the
  /// server sees it. Null when it cannot be checked (offline or before the
  /// database update); the unique index still rejects duplicates on save.
  Future<bool?> isBranchCodeAvailable(String code) async {
    final clean = code.trim().toUpperCase();
    if (!AuthService().isLiveMode || !AuthService().checkSupabaseReady()) {
      return !branches.any((b) => b.inviteCode.toUpperCase() == clean) &&
          !_inviteCodes.any((c) => c.code.toUpperCase() == clean);
    }
    try {
      final r = await Supabase.instance.client.rpc('is_branch_code_available', params: {'p_code': clean});
      return r is bool ? r : null;
    } catch (e) {
      debugPrint('[Kivora] code availability check failed: $e');
      return null;
    }
  }

  /// Creates a new invite code for a branch.
  /// If [revokeExisting] is true, marks prior active codes for this branch as revoked.
  Future<BranchInviteCodeModel> createInviteCode({
    required String branchId,
    required String code,
    int? maxUses = 50,
    DateTime? expiresAt,
    List<String> allowedRoles = const ['member'],
    bool revokeExisting = true,
  }) async {
    final cleanCode = code.trim().toUpperCase();
    final problem = inviteCodeProblem(cleanCode);
    if (problem != null) throw StateError(problem);
    if (maxUses != null && maxUses < 1) throw StateError('Maximum uses must be at least 1.');

    final newId = 'ic-${DateTime.now().millisecondsSinceEpoch}';
    final DateTime? expiry = expiresAt;

    final model = BranchInviteCodeModel(
      id: newId,
      branchId: branchId,
      code: cleanCode,
      createdBy: _currentUserId,
      allowedRoles: allowedRoles,
      maxUses: maxUses,
      usedCount: 0,
      expiresAt: expiry,
      isRevoked: false,
      createdAt: DateTime.now(),
    );

    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      final client = Supabase.instance.client;
      final currentUser = client.auth.currentUser;
      if (currentUser == null) {
        throw StateError('Your session has expired. Please sign in again.');
      }
      if (branchId.trim().isEmpty) {
        throw StateError('No active branch selected. Please create or select a branch first.');
      }
      final userId = currentUser.id;

      // Codes are unique across every branch (case-insensitive). Ask first for a
      // clear message; the unique index still decides if two people race.
      try {
        final available = await client.rpc('is_branch_code_available', params: {'p_code': cleanCode});
        if (available == false) {
          throw StateError('The code "$cleanCode" is already in use. Please choose a different code.');
        }
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] code availability check skipped: ${e.code}');
      }

      final Map<String, dynamic> insertRes;
      try {
        insertRes = await client
            .from('branch_invite_codes')
            .insert({
              'branch_id': branchId,
              'code': cleanCode,
              'created_by': userId,
              'allowed_roles': allowedRoles,
              if (maxUses != null) 'max_uses': maxUses,
              if (expiry != null) 'expires_at': expiry.toUtc().toIso8601String(),
              'used_count': 0,
              'is_revoked': false,
            })
            .select()
            .single();
      } on PostgrestException catch (e) {
        if (e.code == '23505') {
          throw StateError('The invite code "$cleanCode" is already in use. Please choose a different code.');
        }
        if (e.code == '42501') {
          throw StateError(
            'You do not have manager permission for this branch. Please sign out and sign in again, or create a branch first.',
          );
        }
        rethrow;
      }

      final created = BranchInviteCodeModel.fromJson(insertRes);

      // Only once the new code exists: retire the branch's other codes, so a failed
      // insert (e.g. a duplicate code) never leaves the branch without a working code.
      if (revokeExisting) {
        try {
          await client
              .from('branch_invite_codes')
              .update({'is_revoked': true})
              .eq('branch_id', branchId)
              .eq('is_revoked', false)
              .neq('id', created.id);
        } catch (e) {
          debugPrint('[Kivora] Could not revoke older invite codes: $e');
        }
      }

      try {
        await client.from('branches').update({'branch_code': cleanCode}).eq('id', branchId);
      } catch (e) {
        debugPrint('[Kivora] branch code not updated (invite code is still active): $e');
      }

      if (revokeExisting) {
        for (int i = 0; i < _inviteCodes.length; i++) {
          if (_inviteCodes[i].branchId == branchId) {
            _inviteCodes[i] = _inviteCodes[i].copyWith(isRevoked: true);
          }
        }
      }
      _inviteCodes.insert(0, created);
      _updateBranchInviteCode(branchId, cleanCode);
      notifyListeners();
      return created;
    }

    // In-memory store (tests): same uniqueness rule as the database.
    if (_inviteCodes.any((ic) => ic.code.trim().toUpperCase() == cleanCode)) {
      throw StateError('The invite code "$cleanCode" is already in use. Please choose a different code.');
    }
    if (revokeExisting) {
      for (int i = 0; i < _inviteCodes.length; i++) {
        if (_inviteCodes[i].branchId == branchId) {
          _inviteCodes[i] = _inviteCodes[i].copyWith(isRevoked: true);
        }
      }
    }
    _inviteCodes.insert(0, model);
    _updateBranchInviteCode(branchId, cleanCode);
    notifyListeners();
    return model;
  }

  /// Updates an existing invite code's settings (custom code text, revocation, max uses, expiry).
  Future<BranchInviteCodeModel> updateInviteCode({
    required String inviteCodeId,
    required String branchId,
    String? newCode,
    bool? isRevoked,
    int? maxUses,
    bool clearMaxUses = false,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
  }) async {
    final cleanCode = newCode?.trim().toUpperCase();

    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      final client = Supabase.instance.client;
      final updates = <String, dynamic>{};
      if (cleanCode != null) updates['code'] = cleanCode;
      if (isRevoked != null) updates['is_revoked'] = isRevoked;
      if (clearMaxUses) {
        updates['max_uses'] = null;
      } else if (maxUses != null) {
        updates['max_uses'] = maxUses;
      }
      if (clearExpiresAt) {
        updates['expires_at'] = null;
      } else if (expiresAt != null) {
        updates['expires_at'] = expiresAt.toUtc().toIso8601String();
      }

      final Map<String, dynamic> res;
      try {
        res = await client.from('branch_invite_codes').update(updates).eq('id', inviteCodeId).select().single();
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] updateInviteCode error: ${e.code} ${e.message}');
        if (e.code == '23505') throw StateError('That invite code is already in use.');
        throw StateError('Could not update the invite code. You may not have manager access to this branch.');
      }

      final updated = BranchInviteCodeModel.fromJson(res);
      final idx = _inviteCodes.indexWhere((ic) => ic.id == inviteCodeId);
      if (idx != -1) {
        _inviteCodes[idx] = updated;
      }
      if (cleanCode != null && !updated.isRevoked) {
        _updateBranchInviteCode(branchId, cleanCode);
      }
      notifyListeners();
      return updated;
    }

    // Demo / In-Memory Mode
    final idx = _inviteCodes.indexWhere((ic) => ic.id == inviteCodeId);
    if (idx != -1) {
      final existing = _inviteCodes[idx];
      final updated = existing.copyWith(
        code: cleanCode ?? existing.code,
        isRevoked: isRevoked ?? existing.isRevoked,
        maxUses: maxUses,
        clearMaxUses: clearMaxUses,
        expiresAt: expiresAt,
        clearExpiresAt: clearExpiresAt,
      );
      _inviteCodes[idx] = updated;
      if (cleanCode != null && !updated.isRevoked) {
        _updateBranchInviteCode(branchId, cleanCode);
      }
      notifyListeners();
      return updated;
    }
    throw StateError('Invite code not found.');
  }

  /// Revokes an invite code, making it immediately rejected for all future applicants.
  Future<void> revokeInviteCode({
    required String inviteCodeId,
    required String branchId,
  }) async {
    await updateInviteCode(
      inviteCodeId: inviteCodeId,
      branchId: branchId,
      isRevoked: true,
    );
  }

  /// Reactivates a previously revoked invite code and makes it the branch's only
  /// active code. Expired or used-up codes cannot be reactivated: create a new one.
  Future<void> reactivateInviteCode({
    required String inviteCodeId,
    required String branchId,
  }) async {
    final existing = _inviteCodes.where((ic) => ic.id == inviteCodeId).firstOrNull;
    if (existing != null && existing.isExpired) {
      throw StateError('This code has expired. Create a new code instead.');
    }
    if (existing != null && existing.isExhausted) {
      throw StateError('This code has reached its maximum uses. Create a new code instead.');
    }
    final reactivated = await updateInviteCode(
      inviteCodeId: inviteCodeId,
      branchId: branchId,
      isRevoked: false,
    );
    // Retire the other active codes only after this one is live again.
    final others =
        _inviteCodes.where((ic) => ic.branchId == branchId && ic.id != inviteCodeId && !ic.isRevoked).toList();
    for (final other in others) {
      await updateInviteCode(inviteCodeId: other.id, branchId: branchId, isRevoked: true);
    }
    _updateBranchInviteCode(branchId, reactivated.code);
    notifyListeners();
  }

  void _updateBranchInviteCode(String branchId, String newCode) {
    final branch = getBranchById(branchId);
    if (branch != null) {
      final updated = BranchModel(
        id: branch.id,
        name: branch.name,
        organizationType: branch.organizationType,
        address: branch.address,
        contactPhone: branch.contactPhone,
        contactEmail: branch.contactEmail,
        description: branch.description,
        inviteCode: newCode,
        isActive: branch.isActive,
        managerId: branch.managerId,
      );
      _updateOrAddBranch(updated);
    }
  }

  BranchModel? getBranchById(String id) {
    return _branches.cast<BranchModel?>().firstWhere(
          (b) => b?.id == id,
          orElse: () => null,
        );
  }

  void _updateOrAddBranch(BranchModel branch) {
    final idx = _branches.indexWhere((b) => b.id == branch.id);
    if (idx != -1) {
      _branches[idx] = branch;
    } else {
      _branches.add(branch);
    }
  }

  BranchModel addBranch({
    required String name,
    required String organizationType,
    required String address,
    required String contactPhone,
    String contactEmail = '',
    String description = '',
  }) {
    final newId = 'branch-${DateTime.now().millisecondsSinceEpoch}';
    final codePrefix = name.trim().split(RegExp(r'\s+')).first.toUpperCase();
    final newCode = '$codePrefix-2026';

    final branch = BranchModel(
      id: newId,
      name: name,
      organizationType: organizationType,
      address: address,
      contactPhone: contactPhone,
      contactEmail: contactEmail,
      description: description,
      inviteCode: newCode,
      isActive: true,
      managerId: _currentUserEmail.isNotEmpty ? _currentUserEmail : _currentUserId,
    );
    _branches.add(branch);
    _currentBranchId = newId;

    _idFormConfigs[newId] = [
      IdFormFieldModel(
          id: 'photo', label: 'Photo Upload', type: FieldType.photo, isRequired: true, isEnabled: true, order: 0),
      IdFormFieldModel(
          id: 'full_name', label: 'Full Name', type: FieldType.text, isRequired: true, isEnabled: true, order: 1),
      IdFormFieldModel(
          id: 'email', label: 'Email Address', type: FieldType.email, isRequired: true, isEnabled: true, order: 2),
      IdFormFieldModel(
          id: 'phone', label: 'Phone Number', type: FieldType.phone, isRequired: true, isEnabled: true, order: 3),
      IdFormFieldModel(
          id: 'identifier',
          label: 'Identifier / ID Number',
          type: FieldType.text,
          isRequired: true,
          isEnabled: true,
          order: 4),
    ];

    notifyListeners();
    return branch;
  }

  // --- Real Branch Creation (Live Mode vs Demo Mode) ---

  /// Persists a new branch to Supabase in LIVE mode with real IDs and assignments.
  /// Throws clear errors on connection or schema failure. Never returns silent mock data in LIVE mode.
  Future<BranchModel> createBranch({
    required String name,
    required String organizationType,
    required String address,
    required String contactPhone,
    required String contactEmail,
    String description = '',
  }) async {
    // 1. LIVE MODE
    if (AuthService().isLiveMode) {
      if (!AuthService().checkSupabaseReady()) {
        throw StateError(
          'Live database is not connected or credentials are not configured. '
          'Please ensure SUPABASE_URL and SUPABASE_ANON_KEY (or SUPABASE_PUBLISHABLE_KEY) are set.',
        );
      }

      final client = Supabase.instance.client;
      final currentUser = client.auth.currentUser;
      final userId = currentUser?.id;

      if (userId == null) {
        throw StateError(
          'Authentication required: An active Supabase user session is required to create a branch in LIVE mode.',
        );
      }

      // Deduplication check: if this exact branch was just created in this wizard session, return it
      if (_lastCreatedBranch != null &&
          _lastCreatedBranch!.name.trim().toLowerCase() == name.trim().toLowerCase() &&
          _lastCreatedBranch!.address.trim().toLowerCase() == address.trim().toLowerCase()) {
        return _lastCreatedBranch!;
      }

      // Single atomic RPC: organization, branch, manager assignment, invite code
      // and default ID form are created together or not at all. The caller is
      // derived from the session token on the server.
      try {
        final dynamic res = await client.rpc('create_branch', params: {
          'p_name': name.trim(),
          'p_org_type': organizationType,
          'p_address': address,
          'p_contact_phone': contactPhone,
          'p_contact_email': contactEmail,
          'p_description': description,
        });
        final row = Map<String, dynamic>.from(res as Map);
        final created = BranchModel.fromJson(row);

        _updateOrAddBranch(created);
        _currentBranchId = created.id;
        _currentRole = 'manager';
        _membershipStatus = 'approved';
        _lastCreatedBranch = created;
        _idFormConfigs.remove(created.id);

        await _persistCurrentSession();
        await StorageService().clearBranchDraft();
        _branchDraft = null;

        notifyListeners();
        return created;
      } on PostgrestException catch (e) {
        debugPrint('[Kivora] create_branch failed: ${e.code} ${e.message}');
        throw StateError(_friendlyDbError(e, 'Could not create the branch.'));
      }
    }

    // 2. DEMO MODE
    // Deduplication check
    if (_lastCreatedBranch != null &&
        _lastCreatedBranch!.name.trim().toLowerCase() == name.trim().toLowerCase() &&
        _lastCreatedBranch!.address.trim().toLowerCase() == address.trim().toLowerCase()) {
      return _lastCreatedBranch!;
    }

    final newId = 'demo-branch-${DateTime.now().millisecondsSinceEpoch}';
    final codePrefix = name.trim().split(RegExp(r'\s+')).first.toUpperCase();
    final newCode = '$codePrefix-DEMO';

    final branch = BranchModel(
      id: newId,
      name: name,
      organizationType: organizationType,
      address: address,
      contactPhone: contactPhone,
      contactEmail: contactEmail,
      description: description,
      inviteCode: newCode,
      isActive: true,
      managerId: _currentUserEmail.isNotEmpty ? _currentUserEmail : _currentUserId,
    );

    _updateOrAddBranch(branch);
    _currentBranchId = newId;
    _lastCreatedBranch = branch;

    await StorageService().saveSession(branchId: newId);
    await StorageService().clearBranchDraft();
    _branchDraft = null;

    notifyListeners();
    return branch;
  }

  /// Fetches branch details by branch ID.
  /// In LIVE mode: queries Supabase directly and throws on connection error. Never returns mock data.
  /// In DEMO mode: returns from local demo branches.
  Future<BranchModel?> fetchBranch(String branchId) async {
    if (AuthService().isLiveMode) {
      if (!AuthService().checkSupabaseReady()) {
        throw StateError(
          'Live database is not configured or connected. Cannot fetch branch details.',
        );
      }

      try {
        final client = Supabase.instance.client;
        final res = await client.from('branches').select().eq('id', branchId).maybeSingle();

        if (res != null) {
          final branch = BranchModel.fromJson(res);
          _updateOrAddBranch(branch);
          _currentBranchId = branch.id;
          notifyListeners();
          return branch;
        }
      } catch (e) {
        debugPrint('Supabase fetchBranch error: $e');
        rethrow;
      }
      return null;
    }

    return getBranchById(branchId);
  }

  /// Fetches the branch associated with the current authorized manager or member.
  /// In LIVE mode: checks active assignment in `user_branch_assignments` or created branches in `branches`.
  /// Never selects an arbitrary or first branch, and never silently substitutes sample data.
  Future<BranchModel?> fetchCurrentBranch() async {
    if (AuthService().isLiveMode) {
      if (!AuthService().checkSupabaseReady()) {
        throw StateError(
          'Live database is not configured or connected. Cannot fetch current branch.',
        );
      }

      try {
        final client = Supabase.instance.client;
        final userId = client.auth.currentUser?.id;

        if (userId != null) {
          // 1. Check verified branch assignment
          final assignments = await client
              .from('user_branch_assignments')
              .select('branch_id, role, is_active')
              .eq('user_id', userId)
              .eq('is_active', true)
              .order('created_at', ascending: false);

          if (assignments.isNotEmpty) {
            final mgmt = assignments.cast<Map<String, dynamic>?>().firstWhere(
                  (a) => isManagementRole(a?['role'] as String?),
                  orElse: () => null,
                );
            final sel = mgmt ?? assignments.first;
            if (sel['branch_id'] != null) {
              return await fetchBranch(sel['branch_id'] as String);
            }
          }

          // 2. Check branch created by current user
          final created = await client
              .from('branches')
              .select()
              .eq('created_by', userId)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();

          if (created != null) {
            final branch = BranchModel.fromJson(created);
            _currentBranchId = branch.id;
            _updateOrAddBranch(branch);
            notifyListeners();
            return branch;
          }
        }
      } catch (e) {
        debugPrint('Supabase fetchCurrentBranch error: $e');
        rethrow;
      }
      return null;
    }

    // DEMO Mode
    if (_currentBranchId != null) {
      return getBranchById(_currentBranchId!);
    }
    return null;
  }

  // --- Identification Form Configuration Controls for Manager ---

  static List<IdFormFieldModel> _defaultIdFormFields() => [
        IdFormFieldModel(
            id: 'photo', label: 'Identity Photo', type: FieldType.photo, isRequired: true, isEnabled: true, order: 0),
        IdFormFieldModel(
            id: 'full_name', label: 'Full Name', type: FieldType.text, isRequired: true, isEnabled: true, order: 1),
        IdFormFieldModel(
            id: 'email', label: 'Email Address', type: FieldType.email, isRequired: true, isEnabled: true, order: 2),
        IdFormFieldModel(
            id: 'phone', label: 'Phone Number', type: FieldType.phone, isRequired: true, isEnabled: true, order: 3),
        IdFormFieldModel(
            id: 'student_id',
            label: 'Student / Employee ID',
            type: FieldType.text,
            isRequired: true,
            isEnabled: true,
            order: 4),
      ];

  List<IdFormFieldModel> getIdFormConfig(String branchId) {
    final list = _idFormConfigs[branchId];
    if (list != null) {
      final sorted = List<IdFormFieldModel>.from(list);
      sorted.sort((a, b) => a.order.compareTo(b.order));
      return sorted;
    }
    return _defaultIdFormFields();
  }

  /// Loads the branch's identification form from the database (LIVE mode).
  Future<List<IdFormFieldModel>> loadIdFormConfig(String branchId) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady() && branchId.isNotEmpty) {
      try {
        final row = await Supabase.instance.client
            .from('branch_id_form_configs')
            .select('fields')
            .eq('branch_id', branchId)
            .maybeSingle();
        final fields = row?['fields'];
        if (fields is List) {
          _idFormConfigs[branchId] =
              fields.whereType<Map>().map((f) => IdFormFieldModel.fromJson(Map<String, dynamic>.from(f))).toList();
          notifyListeners();
        }
      } catch (e) {
        debugPrint('[Kivora] loadIdFormConfig error: $e');
      }
    }
    return getIdFormConfig(branchId);
  }

  /// Saves the form locally and, in LIVE mode, to branch_id_form_configs.
  /// Throws a [StateError] with a readable message if the save fails.
  Future<void> saveIdFormConfig(String branchId, List<IdFormFieldModel> newFields) async {
    final ordered = List<IdFormFieldModel>.from(newFields);
    for (int i = 0; i < ordered.length; i++) {
      ordered[i].order = i;
    }
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      try {
        await Supabase.instance.client.from('branch_id_form_configs').upsert(
          {
            'branch_id': branchId,
            'fields': ordered.map((f) => f.toJson()).toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          onConflict: 'branch_id',
        );
      } on PostgrestException catch (e) {
        throw StateError(_friendlyDbError(e, 'Could not save the form settings.'));
      }
    }
    _idFormConfigs[branchId] = ordered;
    notifyListeners();
  }

  void updateField(String branchId, IdFormFieldModel updatedField) {
    final list = _idFormConfigs[branchId] ?? getIdFormConfig(branchId);
    final idx = list.indexWhere((f) => f.id == updatedField.id);
    if (idx != -1) {
      list[idx] = updatedField;
      _idFormConfigs[branchId] = list;
      notifyListeners();
    }
  }

  void addCustomField(
    String branchId, {
    required String label,
    required FieldType type,
    bool isRequired = false,
  }) {
    final list = _idFormConfigs[branchId] ?? getIdFormConfig(branchId);
    final fieldId = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    list.add(
      IdFormFieldModel(
        id: fieldId,
        label: label,
        type: type,
        isRequired: isRequired,
        isEnabled: true,
        order: list.length,
      ),
    );
    _idFormConfigs[branchId] = list;
    notifyListeners();
  }

  void removeField(String branchId, String fieldId) {
    final list = _idFormConfigs[branchId] ?? getIdFormConfig(branchId);
    list.removeWhere((f) => f.id == fieldId);
    _idFormConfigs[branchId] = list;
    notifyListeners();
  }

  void reorderFields(String branchId, int oldIndex, int newIndex) {
    final list = _idFormConfigs[branchId] ?? getIdFormConfig(branchId);
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    for (int i = 0; i < list.length; i++) {
      list[i].order = i;
    }
    _idFormConfigs[branchId] = list;
    notifyListeners();
  }

  // --- Membership Applications ---

  /// Records an application in local state only (DEMO mode, and the local
  /// mirror of a request that LIVE mode has already saved).
  MembershipApplicationModel submitApplication({
    required String branchId,
    required String inviteCode,
    String? inviteCodeId,
    required String userName,
    required String userEmail,
    required Map<String, dynamic> submittedData,
    bool photoAttached = false,
    String? photoUrl,
    String? applicationId,
  }) {
    final branch = getBranchById(branchId);
    final branchName = branch?.name ?? 'Branch';

    final app = MembershipApplicationModel(
      id: applicationId ?? 'app-${DateTime.now().millisecondsSinceEpoch}',
      userId: _currentUserId,
      userName: userName,
      userEmail: userEmail,
      branchId: branchId,
      branchName: branchName,
      inviteCode: inviteCode,
      inviteCodeId: inviteCodeId,
      submittedData: Map.from(submittedData),
      photoAttached: photoAttached,
      photoUrl: photoUrl,
      status: 'pending',
      submittedAt: DateTime.now(),
    );

    _applications.removeWhere((a) => a.userEmail.toLowerCase() == userEmail.toLowerCase() && a.branchId == branchId);
    _applications.add(app);
    _currentApplication = app;
    _currentBranchId = branchId;
    _membershipStatus = 'pending';
    _removedBranchName = null;
    if (!AuthService().isLiveMode) {
      // One open request per branch: sending again updates it.
      final open = _demoRequests.indexWhere((r) => r.branchId == branchId && r.isOpen);
      final rec = MembershipRequestRecord(
          id: app.id, branchId: branchId, branchName: branchName, status: 'pending', createdAt: DateTime.now());
      if (open == -1) {
        _demoRequests.add(rec);
      } else {
        _demoRequests[open] = rec;
      }
    }

    if (!AuthService().isLiveMode) {
      // Mirrors the database trigger that counts invite usage.
      final cleanCode = inviteCode.trim().toUpperCase();
      final icIndex = _inviteCodes.indexWhere((c) =>
          (inviteCodeId != null && c.id == inviteCodeId) ||
          (c.branchId == branchId && c.code.toUpperCase() == cleanCode));
      if (icIndex != -1) {
        final oldCode = _inviteCodes[icIndex];
        _inviteCodes[icIndex] = oldCode.copyWith(usedCount: oldCode.usedCount + 1);
      }
    }

    StorageService().saveSession(branchId: branchId, membershipStatus: 'pending');
    notifyListeners();
    return app;
  }

  /// Submits a membership request. In LIVE mode the request is saved through
  /// the submit_membership_request RPC (which re-validates the invite code on
  /// the server) before anything is shown as pending. Throws [StateError] with
  /// a readable message on failure.
  Future<MembershipApplicationModel> submitMembershipRequest({
    required String branchId,
    required String inviteCode,
    String? inviteCodeId,
    required String userName,
    required String userEmail,
    required Map<String, dynamic> submittedData,
    bool photoAttached = false,
    String? photoPath,
  }) async {
    String? requestId;
    String resolvedBranchId = branchId;

    if (AuthService().isLiveMode) {
      if (!AuthService().checkSupabaseReady()) {
        throw StateError('The app is not connected to the Kivora database.');
      }
      try {
        final dynamic res = await Supabase.instance.client.rpc('submit_membership_request', params: {
          'p_invite_code': inviteCode,
          'p_submitted_data': submittedData,
          'p_photo_path': photoPath,
        });
        final row = Map<String, dynamic>.from(res as Map);
        requestId = row['id'] as String?;
        resolvedBranchId = row['branch_id'] as String? ?? branchId;
        inviteCodeId = row['invite_code_id'] as String? ?? inviteCodeId;
      } on PostgrestException catch (e) {
        throw StateError(_friendlyDbError(e, 'Could not submit your request.'));
      }
    }

    return submitApplication(
      branchId: resolvedBranchId,
      inviteCode: inviteCode,
      inviteCodeId: inviteCodeId,
      userName: userName,
      userEmail: userEmail,
      submittedData: submittedData,
      photoAttached: photoAttached,
      photoUrl: photoPath,
      applicationId: requestId,
    );
  }

  Future<List<MembershipApplicationModel>> fetchApplicationsForBranch(String branchId) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      try {
        final client = Supabase.instance.client;
        // Two foreign keys point at profiles (user_id, reviewed_by), so the
        // embed must name the one we want or PostgREST rejects the query.
        final res = await client
            .from('branch_membership_requests')
            .select('id, branch_id, user_id, invite_code_id, requested_role, status, decision_reason, '
                'photo_url, submitted_data, created_at, reviewed_at, '
                'applicant:profiles!branch_membership_requests_user_id_fkey(full_name, email, avatar_url), '
                'branches(name, branch_code), branch_invite_codes(code)')
            .eq('branch_id', branchId)
            .order('created_at', ascending: false);

        final apps = <MembershipApplicationModel>[];
        for (final row in res) {
          final profile = row['applicant'] as Map<String, dynamic>?;
          final branchData = row['branches'] as Map<String, dynamic>?;
          final inviteData = row['branch_invite_codes'] as Map<String, dynamic>?;
          final directPhoto = row['photo_url'] as String?;
          final photoRef =
              (directPhoto != null && directPhoto.isNotEmpty) ? directPhoto : profile?['avatar_url'] as String?;
          final photo = await resolvePhotoUrl(photoRef);
          apps.add(MembershipApplicationModel(
            id: row['id'] as String,
            userId: row['user_id'] as String,
            userName: profile?['full_name'] as String? ?? 'Applicant',
            userEmail: profile?['email'] as String? ?? '',
            branchId: row['branch_id'] as String,
            branchName: branchData?['name'] as String? ?? 'Branch',
            inviteCode: inviteData?['code'] as String? ?? branchData?['branch_code'] as String? ?? '',
            inviteCodeId: row['invite_code_id'] as String?,
            submittedData:
                (row['submitted_data'] is Map) ? Map<String, dynamic>.from(row['submitted_data'] as Map) : {},
            photoAttached: photo != null,
            photoUrl: photo,
            status: row['status'] as String? ?? 'pending',
            submittedAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ?? DateTime.now(),
            reviewedAt: DateTime.tryParse(row['reviewed_at']?.toString() ?? ''),
            reviewerNotes: row['decision_reason'] as String?,
          ));
        }
        _applications.removeWhere((a) => a.branchId == branchId);
        _applications.addAll(apps);
        notifyListeners();
      } catch (e) {
        debugPrint('Supabase fetchApplicationsForBranch error: $e');
        _lastError = 'Could not load membership requests.';
        rethrow;
      }
    }
    return getApplicationsForBranch(branchId);
  }

  /// Fetches real members belonging to the branch in LIVE mode
  Future<List<MemberProfileModel>> fetchBranchMembers(String branchId) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      try {
        final client = Supabase.instance.client;
        final res = await client
            .from('user_branch_assignments')
            .select('id, user_id, role, is_active, created_at, profiles(full_name, email, avatar_url), branches(name)')
            .eq('branch_id', branchId)
            .eq('is_active', true);
        final private = await PrivateDetails.ofBranch(client, branchId, [for (final r in res) r['user_id'] as String]);

        _members.clear();
        for (final row in res) {
          final profile = row['profiles'] as Map<String, dynamic>?;
          final branchData = row['branches'] as Map<String, dynamic>?;
          final memId = row['id'] as String;
          final avatar = profile?['avatar_url'] as String?;
          final mem = MemberProfileModel(
            memberId: memId,
            name: profile?['full_name'] as String? ?? 'Member',
            email: profile?['email'] as String? ?? '',
            phone: private[row['user_id']]?.phone ?? '',
            branchId: branchId,
            branchName: branchData?['name'] as String? ?? 'Branch',
            role: (row['role'] as String? ?? 'member').toUpperCase(),
            status: (row['is_active'] as bool? ?? true) ? 'Active' : 'Inactive',
            photoAttached: avatar != null && avatar.isNotEmpty,
            submittedFields: {
              if (private[row['user_id']]?.identifierCode != null) 'ID': private[row['user_id']]!.identifierCode!,
            },
            joinedAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ?? DateTime.now(),
          );
          _members[memId] = mem;
        }
        notifyListeners();
        return _members.values.toList();
      } catch (e) {
        debugPrint('[Kivora] fetchBranchMembers note: $e');
      }
    }
    return _members.values.toList();
  }

  /// Updates the cached display name after the profile was saved elsewhere.
  void applyCurrentUserName(String name) {
    if (name.trim().isEmpty) return;
    _currentUserName = name.trim();
    _persistCurrentSession();
    notifyListeners();
  }

  /// Updates authenticated user profile in Supabase and local state
  Future<void> updateUserProfile({
    required String name,
    String? phone,
    String? studentId,
  }) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      final client = Supabase.instance.client;
      final userId = client.auth.currentUser?.id;
      if (userId == null) throw StateError('Please sign in again.');
      try {
        await client.from('profiles').update({
          'full_name': name.trim(),
          if (phone != null && phone.isNotEmpty) 'phone_number': phone.trim(),
          if (studentId != null && studentId.isNotEmpty) 'identifier_code': studentId.trim(),
        }).eq('id', userId);
      } on PostgrestException catch (e) {
        throw StateError(_friendlyDbError(e, 'Could not save your profile.'));
      }
    }
    _currentUserName = name.trim();
    await _persistCurrentSession();
    notifyListeners();
  }

  List<MembershipApplicationModel> getApplicationsForBranch(String branchId) {
    return _applications.where((a) => a.branchId == branchId).toList();
  }

  String? getApplicationStatus(String appId) {
    return getApplicationById(appId)?.status;
  }

  List<MembershipApplicationModel> getPendingApplications(String branchId) {
    return _applications.where((a) => a.branchId == branchId && a.status == 'pending').toList();
  }

  MembershipApplicationModel? getApplicationById(String appId) {
    return _applications.cast<MembershipApplicationModel?>().firstWhere(
          (a) => a?.id == appId,
          orElse: () => null,
        );
  }

  Future<void> approveApplication(String applicationId) => _reviewApplication(applicationId, 'approved');

  Future<void> rejectApplication(String applicationId, {String? reason}) =>
      _reviewApplication(applicationId, 'rejected', reason: reason);

  /// Records a manager's decision. In LIVE mode the decision goes through the
  /// Kivora server (which also emails the applicant); if the server cannot be
  /// reached, the database RPC is called directly so the decision still saves.
  Future<void> _reviewApplication(String applicationId, String decision, {String? reason}) async {
    final app = getApplicationById(applicationId);
    if (app == null) return;

    if (AuthService().isLiveMode) {
      if (!AuthService().checkSupabaseReady()) {
        throw StateError('The app is not connected to the Kivora database.');
      }
      bool saved = false;
      try {
        final response = await AuthService().postJson(
          '/api/membership/review',
          {
            'requestId': applicationId,
            'status': decision,
            if (reason != null && reason.trim().isNotEmpty) 'reviewNote': reason.trim(),
          },
          authenticated: true,
          timeout: const Duration(seconds: 20),
        );
        if (response.isSuccess) {
          saved = true;
        } else if (response.statusCode < 500) {
          throw StateError(response.error ?? 'Could not save the decision.');
        }
      } on ApiUnreachableException catch (e) {
        debugPrint('[Kivora] Review API unreachable, using database directly: $e');
      }

      if (!saved) {
        try {
          await Supabase.instance.client.rpc('review_membership_request', params: {
            'p_request_id': applicationId,
            'p_decision': decision,
            'p_reason': reason,
          });
        } on PostgrestException catch (e) {
          throw StateError(_friendlyDbError(e, 'Could not save the decision.'));
        }
      }
    }

    app.status = decision;
    app.reviewedAt = DateTime.now();
    app.reviewerNotes = reason;

    if (decision == 'approved') {
      if (AuthService().isLiveMode) {
        await fetchBranchMembers(app.branchId);
      } else {
        final memId = 'usr-${DateTime.now().millisecondsSinceEpoch}';
        _members[memId] = MemberProfileModel(
          memberId: memId,
          name: app.userName,
          email: app.userEmail,
          phone: app.submittedData['phone']?.toString() ?? '',
          branchId: app.branchId,
          branchName: app.branchName,
          role: 'Member',
          status: 'Active',
          photoAttached: app.photoAttached,
          submittedFields: Map.from(app.submittedData),
          joinedAt: DateTime.now(),
        );
      }
    }

    if (_currentUserEmail.toLowerCase() == app.userEmail.toLowerCase()) {
      _currentApplication = app;
      _membershipStatus = decision;
      if (decision == 'approved') {
        _currentRole = 'member';
        _removedBranchName = null;
      }
      final i = _demoRequests.lastIndexWhere((r) => r.branchId == app.branchId && r.isOpen);
      if (i != -1) _demoRequests[i] = _demoRequests[i].copyWith(status: decision, decidedAt: DateTime.now());
    }
    notifyListeners();
  }

  // --- Attendance ---

  /// Adds a sign-in to local state (DEMO mode).
  void recordSignIn({
    required String memberId,
    required String memberName,
    required String memberEmail,
    required String branchId,
    required String verificationMethod,
  }) {
    final record = AttendanceRecordModel(
      id: 'att-${DateTime.now().millisecondsSinceEpoch}',
      memberId: memberId,
      memberName: memberName,
      memberEmail: memberEmail,
      branchId: branchId,
      signInTime: DateTime.now(),
      verificationMethod: verificationMethod,
    );
    _attendanceRecords.insert(0, record);
    notifyListeners();
  }

  /// Checks the current user in to (or out of) the check-in session
  /// [sessionId]. The server decides everything (whether the session is open,
  /// timestamp, geofence distance, status); the device only supplies its
  /// readings. A check-in without a session is refused.
  /// Throws [StateError] with a readable message on failure.
  Future<AttendanceResult> recordAttendance({
    required String action,
    String? sessionId,
    double? latitude,
    double? longitude,
    double? accuracyMeters,
    bool? biometricVerified,
    String? wifiSsid,
    String? wifiBssid,
    Map<String, dynamic> clientMetadata = const {},
  }) async {
    if (AuthService().isLiveMode) {
      if (!AuthService().checkSupabaseReady()) {
        throw StateError('The app is not connected to the Kivora database.');
      }
      try {
        final dynamic res = await Supabase.instance.client.rpc('record_attendance', params: {
          'p_action': action,
          'p_branch_id': _currentBranchId,
          'p_latitude': latitude,
          'p_longitude': longitude,
          'p_accuracy_meters': accuracyMeters,
          'p_biometric_verified': biometricVerified,
          'p_wifi_ssid': wifiSsid,
          'p_wifi_bssid': wifiBssid,
          'p_client_metadata': clientMetadata,
          'p_session_id': sessionId,
        });
        final result = AttendanceResult.fromJson(Map<String, dynamic>.from(res as Map));
        if (result.success && !result.alreadyRecorded && action == 'check_in') {
          _attendanceRecords.removeWhere((r) => r.id == result.recordId);
          _attendanceRecords.insert(
            0,
            AttendanceRecordModel(
              id: result.recordId ?? 'att-${DateTime.now().millisecondsSinceEpoch}',
              memberId: _currentUserId,
              memberName: _currentUserName,
              memberEmail: _currentUserEmail,
              branchId: _currentBranchId ?? '',
              signInTime: result.checkInTime ?? DateTime.now(),
              verificationMethod: result.factorSummary,
              status: result.status ?? 'present',
              verificationStatus: result.overall,
            ),
          );
          notifyListeners();
        }
        return result;
      } on PostgrestException catch (e) {
        throw StateError(_friendlyDbError(e, 'Could not record attendance.'));
      }
    }

    // DEMO mode: the same session rules, checked against the offline store.
    if (action == 'check_in' && sessionId == null) {
      throw StateError('Choose a check-in session. You can only check in while a session published by your branch admin is open.');
    }
    final String message;
    final String? sessionTitle;
    if (sessionId != null) {
      message = VerificationSessionService().offlineCheckIn(sessionId, action: action);
      if (message.startsWith('You have already')) {
        return AttendanceResult(
            success: true, alreadyRecorded: true, action: action, overall: 'passed', message: message);
      }
      sessionTitle = VerificationSessionService.offlineTitle(sessionId);
    } else {
      message = 'You have checked out.';
      sessionTitle = null;
    }
    if (action == 'check_in') {
      recordSignIn(
        memberId: AuthService().currentUserId ?? _currentUserId,
        memberName: _currentUserName.isNotEmpty ? _currentUserName : _currentUserEmail.split('@').first,
        memberEmail: _currentUserEmail,
        branchId: _currentBranchId ?? '',
        verificationMethod: 'Demo verification',
      );
    }
    return AttendanceResult(
      success: true,
      action: action,
      overall: 'passed',
      status: 'present',
      gps: latitude != null ? 'passed' : 'unavailable',
      biometric: biometricVerified == true ? 'passed' : 'unavailable',
      wifi: wifiSsid != null || wifiBssid != null ? 'passed' : 'unavailable',
      checkInTime: DateTime.now(),
      checkOutTime: action == 'check_out' ? DateTime.now() : null,
      branchName: currentBranch?.name,
      sessionTitle: sessionTitle,
      message: message,
    );
  }

  /// Loads attendance for a branch (manager) or for the signed-in user.
  Future<List<AttendanceRecordModel>> fetchAttendance(
      {String? branchId, bool mineOnly = false, int limit = 200}) async {
    if (!(AuthService().isLiveMode && AuthService().checkSupabaseReady())) {
      return _attendanceRecords
          .where((r) =>
              (branchId == null || r.branchId == branchId) &&
              (!mineOnly || r.memberId == (AuthService().currentUserId ?? _currentUserId)))
          .toList();
    }
    final client = Supabase.instance.client;
    final myId = client.auth.currentUser?.id ?? '';
    var query = client
        .from('attendance_records')
        .select('id, user_id, branch_id, check_in_time, check_out_time, duration_seconds, status, '
            'overall_verification_status, profiles(full_name, email), schedule_sessions(title)');
    if (branchId != null) query = query.eq('branch_id', branchId);
    if (mineOnly) query = query.eq('user_id', myId);
    final rows = await query.order('check_in_time', ascending: false).limit(limit);

    final records = <AttendanceRecordModel>[];
    for (final row in rows) {
      final profile = row['profiles'] as Map<String, dynamic>?;
      final session = row['schedule_sessions'] as Map<String, dynamic>?;
      final checkIn = DateTime.tryParse(row['check_in_time']?.toString() ?? '');
      if (checkIn == null) continue;
      records.add(AttendanceRecordModel(
        id: row['id'] as String,
        memberId: row['user_id'] as String,
        memberName: profile?['full_name'] as String? ?? 'Member',
        memberEmail: profile?['email'] as String? ?? '',
        branchId: row['branch_id'] as String,
        signInTime: checkIn.toLocal(),
        signOutTime: DateTime.tryParse(row['check_out_time']?.toString() ?? '')?.toLocal(),
        verificationMethod: session?['title'] as String? ?? 'Attendance',
        status: row['status'] as String? ?? 'present',
        verificationStatus: row['overall_verification_status'] as String? ?? 'passed',
      ));
    }
    _attendanceRecords.removeWhere((r) =>
        records.any((n) => n.id == r.id) ||
        (branchId != null && r.branchId == branchId) ||
        (mineOnly && r.memberId == myId));
    _attendanceRecords.insertAll(0, records);
    _attendanceRecords.sort((a, b) => b.signInTime.compareTo(a.signInTime));
    notifyListeners();
    return records;
  }

  /// Sets the branch geofence used to verify check-ins (managers only).
  Future<void> updateBranchLocation({
    required String branchId,
    required double latitude,
    required double longitude,
    required int radiusMeters,
  }) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      try {
        final rows = await Supabase.instance.client
            .from('branches')
            .update({'latitude': latitude, 'longitude': longitude, 'geofence_radius_meters': radiusMeters})
            .eq('id', branchId)
            .select('id');
        if (rows.isEmpty) {
          throw StateError('Only a manager of this branch can change its location.');
        }
      } on PostgrestException catch (e) {
        throw StateError(_friendlyDbError(e, 'Could not save the branch location.'));
      }
    }
    final branch = getBranchById(branchId);
    if (branch != null) {
      _updateOrAddBranch(branch.copyWith(latitude: latitude, longitude: longitude, geofenceRadiusMeters: radiusMeters));
    }
    notifyListeners();
  }

  MemberProfileModel? getMemberById(String memberId) {
    return _members[memberId];
  }

  /// Uploads an ID photo to the private 'id-documents' bucket under the user's
  /// own folder and returns its storage path (not a URL: signed URLs expire).
  /// Throws [StateError] if the upload fails in LIVE mode.
  Future<String?> uploadPhotoToSupabase(Uint8List bytes, String filename) async {
    if (AuthService().isLiveMode && AuthService().checkSupabaseReady()) {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null) throw StateError('Please sign in again to upload your photo.');
      final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : 'jpg';
      final contentType = switch (ext) { 'png' => 'image/png', 'webp' => 'image/webp', _ => 'image/jpeg' };
      final path = '$userId/$filename';
      try {
        await Supabase.instance.client.storage.from('id-documents').uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(upsert: true, contentType: contentType),
            );
        return path;
      } on StorageException catch (e) {
        debugPrint('Photo upload failed: ${e.statusCode} ${e.message}');
        throw StateError(e.message.toLowerCase().contains('size')
            ? 'The photo is too large. Please choose one under 5 MB.'
            : 'Could not upload your photo. Please try again.');
      }
    }
    return 'demo_photo.jpg';
  }

  /// Turns a stored photo reference into a viewable URL (signed for 1 hour).
  Future<String?> resolvePhotoUrl(String? ref) async {
    if (ref == null || ref.isEmpty) return null;
    if (ref.startsWith('http')) return ref;
    if (!(AuthService().isLiveMode && AuthService().checkSupabaseReady())) return null;
    try {
      return await Supabase.instance.client.storage.from('id-documents').createSignedUrl(ref, 3600);
    } catch (e) {
      debugPrint('[Kivora] Could not sign photo URL: $e');
      return null;
    }
  }

  /// Converts database errors into messages that are safe to show users.
  /// Messages raised by our own SQL functions are already user-facing.
  static String _friendlyDbError(PostgrestException e, String fallback) {
    switch (e.code) {
      case '42501':
      case 'P0002':
      case '22023':
      case '23505':
      case '55000':
        return e.message;
      case 'PGRST202':
        return 'The database needs to be updated (migration 00015). Please contact the administrator.';
      default:
        return fallback;
    }
  }
}

/// Server-decided outcome of a check-in or check-out (see record_attendance RPC).
class AttendanceResult {
  final bool success;
  final bool alreadyRecorded;
  final String action;
  final String overall;
  final String? status;
  final String gps;
  final String biometric;
  final String wifi;
  final double? distanceMeters;
  final int? radiusMeters;
  final String? recordId;
  final DateTime? checkInTime;
  final DateTime? checkOutTime;
  final int? durationSeconds;
  final String? sessionTitle;
  final String? branchName;
  final String? message;

  const AttendanceResult({
    required this.success,
    required this.action,
    required this.overall,
    this.alreadyRecorded = false,
    this.status,
    this.gps = 'unavailable',
    this.biometric = 'unavailable',
    this.wifi = 'unavailable',
    this.distanceMeters,
    this.radiusMeters,
    this.recordId,
    this.checkInTime,
    this.checkOutTime,
    this.durationSeconds,
    this.sessionTitle,
    this.branchName,
    this.message,
  });

  factory AttendanceResult.fromJson(Map<String, dynamic> json) => AttendanceResult(
        success: json['success'] as bool? ?? false,
        alreadyRecorded: json['already_recorded'] as bool? ?? false,
        action: json['action'] as String? ?? 'check_in',
        overall: json['overall'] as String? ?? 'needs_review',
        status: json['status'] as String?,
        gps: json['gps'] as String? ?? 'unavailable',
        biometric: json['biometric'] as String? ?? 'unavailable',
        wifi: json['wifi'] as String? ?? 'unavailable',
        distanceMeters: (json['distance_m'] as num?)?.toDouble(),
        radiusMeters: (json['radius_m'] as num?)?.toInt(),
        recordId: json['record_id'] as String?,
        checkInTime: DateTime.tryParse(json['check_in_time']?.toString() ?? '')?.toLocal(),
        checkOutTime: DateTime.tryParse(json['check_out_time']?.toString() ?? '')?.toLocal(),
        durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
        sessionTitle: json['session_title'] as String?,
        branchName: json['branch_name'] as String?,
        message: json['message'] as String?,
      );

  String get factorSummary {
    final parts = <String>[
      if (biometric == 'passed') 'Fingerprint',
      if (gps == 'passed') 'GPS',
      if (wifi == 'passed') 'Wi-Fi',
    ];
    return parts.isEmpty ? 'Pending review' : parts.join(' + ');
  }
}

/// One of my membership requests, for the request history.
class MembershipRequestRecord {
  const MembershipRequestRecord({
    required this.id,
    required this.branchId,
    required this.branchName,
    required this.status,
    required this.createdAt,
    this.reason,
    this.decidedAt,
  });

  final String id;
  final String branchId;
  final String branchName;

  /// pending, approved, rejected, needs_information or cancelled.
  final String status;
  final String? reason;
  final DateTime createdAt;
  final DateTime? decidedAt;

  bool get isOpen => status == 'pending' || status == 'needs_information';

  factory MembershipRequestRecord.fromRow(Map<String, dynamic> r) => MembershipRequestRecord(
        id: r['id'] as String,
        branchId: r['branch_id'] as String? ?? '',
        branchName: (r['branch_name'] as String?)?.trim().isNotEmpty == true ? r['branch_name'] as String : 'Branch',
        status: r['status'] as String? ?? 'pending',
        reason: r['decision_reason'] as String?,
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
        decidedAt: DateTime.tryParse(r['reviewed_at']?.toString() ?? '')?.toLocal(),
      );

  MembershipRequestRecord copyWith({String? status, DateTime? decidedAt}) => MembershipRequestRecord(
        id: id,
        branchId: branchId,
        branchName: branchName,
        status: status ?? this.status,
        createdAt: createdAt,
        reason: reason,
        decidedAt: decidedAt ?? this.decidedAt,
      );
}
