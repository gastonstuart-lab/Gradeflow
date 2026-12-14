import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:gradeflow/config/equipment_live_safety.dart';
import 'package:gradeflow/config/equipment_staging_safety.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

class EquipmentStagingSession {
  const EquipmentStagingSession({required this.schoolKey,required this.schoolToday,
    required this.teacher,required this.administrator,required this.gateway});
  final String schoolKey,schoolToday;
  final bool teacher,administrator;
  final IsolatedEquipmentBookingAdapter gateway;
}

/// Uses the normal Firebase session; no synthetic credentials or direct
/// Firestore calls. A changed UID/project/school cannot retarget a retry.
class AuthenticatedEquipmentGateway {
  AuthenticatedEquipmentGateway(this.uid);
  final String uid;

  static String? get _activeCallableName {
    if (!FirebaseService.isAvailable || Firebase.apps.isEmpty) return null;
    final activeProjectId = Firebase.app().options.projectId;
    if (EquipmentStagingSafety.routeAvailable &&
        activeProjectId == EquipmentStagingSafety.projectId) {
      return 'equipmentStagingCommand';
    }
    if (EquipmentLiveSafety.routeAvailable &&
        activeProjectId == EquipmentLiveSafety.projectId) {
      return 'equipmentCommand';
    }
    return null;
  }

  static bool get available => _activeCallableName != null;

  void _assertSession() {
    if (!available || FirebaseAuth.instance.currentUser?.uid != uid) {
      throw const SharedEquipmentFailure(
          'denied', 'Equipment Centre session is unavailable.');
    }
  }

  Future<Map<String, dynamic>> _call(Map<String, dynamic> data) async {
    _assertSession();
    final callableName = _activeCallableName;
    if (callableName == null) {
      throw const SharedEquipmentFailure(
          'denied', 'Equipment Centre session is unavailable.');
    }
    try {
      final response = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(callableName,
              options: HttpsCallableOptions(
                  timeout: const Duration(seconds: 25)))
          .call<Map<String, dynamic>>({...data, 'expectedUid': uid});
      _assertSession();
      return Map<String, dynamic>.from(response.data);
    } on FirebaseFunctionsException catch(e) {
      _assertSession();
      throw mapFunctionsException(e);
    }
  }

  /// Preserves specific server denial reasons (such as pickup period window
  /// or class ownership) instead of masking them behind a generic access error.
  static SharedEquipmentFailure mapFunctionsException(
    FirebaseFunctionsException e,
  ) {
    final details = e.details;
    final domain = details is Map ? details['equipmentCode'] : null;
    final code = ['invalid', 'denied', 'capacity', 'conflict'].contains(domain)
        ? domain as String
        : e.code == 'permission-denied' || e.code == 'unauthenticated'
            ? 'denied'
            : 'unconfirmed';
    final serverMessage = e.message?.trim();
    return SharedEquipmentFailure(
      code,
      code == 'denied'
          ? (domain == 'denied' &&
                  serverMessage != null &&
                  serverMessage.isNotEmpty
              ? serverMessage
              : 'Your equipment access is unavailable. Reopen Equipment Centre.')
          : code == 'unconfirmed'
              ? 'The server did not confirm the operation. Refresh before retrying.'
              : e.message ?? 'The equipment operation was rejected.',
    );
  }

  Future<EquipmentStagingSession> open() async {
    final response=await _call({'action':'context'});
    final school=response['schoolKey'], day=response['schoolToday'];
    final teacher=response['teacher'], admin=response['administrator'];
    if(school is! String || !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(school) ||
       day is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) ||
       DateTime.tryParse(day)==null || teacher is! bool || admin is! bool || (!teacher&&!admin)) {
      throw const SharedEquipmentFailure(
          'invalid', 'Invalid Equipment Centre session response.');
    }
    final gateway=IsolatedEquipmentBookingAdapter(schoolKey:school,request:(command){
      if(command['schoolKey']!=school) {
        throw const SharedEquipmentFailure('denied','School access changed.');
      }
      final body=Map<String,dynamic>.from(command)..remove('schoolKey');
      return _call({...body,'expectedSchool':school});
    });
    return EquipmentStagingSession(schoolKey:school,schoolToday:day,
      teacher:teacher,administrator:admin,gateway:gateway);
  }
}
