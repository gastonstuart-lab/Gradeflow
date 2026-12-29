import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'dart:convert';
import 'package:gradeflow/models/user.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/services/google_auth_service.dart';
import 'package:gradeflow/services/migration_service.dart';
import 'package:gradeflow/config/planner_v2_staging_safety.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';

class AuthService extends ChangeNotifier {
  static const String _currentUserKey = 'current_user';
  static const String _usersKey = 'users';

  static const bool demoLoginAvailable = GradeFlowExistingProjectPreview.enabled;
  User? _currentUser;
  bool _isLoading = false;
  bool _initialized = false;
  String? _lastErrorMessage;
  GoogleAuthService? _googleAuth;

  User? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _currentUser != null;
  bool get isInitialized => _initialized;
  String? get lastErrorMessage => _lastErrorMessage;

  void setGoogleAuthService(GoogleAuthService service) {
    _googleAuth ??= service;
  }

  Future<void> initialize() async {
    if (_initialized || _isLoading) return;
    _isLoading = true;
    // Do not notify here to avoid setState/markNeedsBuild during build

    try {
      if (kIsWeb && !FirebaseService.isInitialized) {
        await FirebaseService.maybeInitialize();
      }

      if (FirebaseService.isAvailable) {
        final u = fb.FirebaseAuth.instance.currentUser;
        if (u != null) {
          _currentUser = _userFromFirebase(u);
          await RepositoryFactory.initialize(userId: u.uid);
          if (!PlannerV2StagingSafety.authenticatedV2Mode) {
            await MigrationService.maybeMigrateLocalToFirestore(userId: u.uid);
          }
          return;
        }
      }

      // A remembered profile is not proof of Firebase authentication.
      // Preserve the cache for recovery, but require sign-in to restore access.
    } catch (e) {
      debugPrint('Failed to load current user: $e');
    } finally {
      _isLoading = false;
      _initialized = true;
      notifyListeners();
    }
  }

  User _userFromFirebase(
    fb.User u, {
    String? fullNameOverride,
    String? schoolName,
  }) {
    final overrideName = fullNameOverride?.trim();
    final firebaseName = u.displayName?.trim();
    final resolvedName = (overrideName != null && overrideName.isNotEmpty)
        ? overrideName
        : (firebaseName != null && firebaseName.isNotEmpty)
            ? firebaseName
            : (u.email ?? '');
    return User(
      userId: u.uid,
      email: u.email ?? '',
      fullName: resolvedName,
      schoolName: schoolName,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  static String friendlyFirebaseAuthError(fb.FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'An account with this email already exists. Try signing in instead.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'weak-password':
        return 'Password is too weak. Use at least 6 characters.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password. Please check your details.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'operation-not-allowed':
        return 'Email/password sign-in is not enabled for this workspace.';
      case 'network-request-failed':
        return 'Network error. Please check your connection and try again.';
      default:
        return e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'Authentication failed. Please try again.';
    }
  }

  Future<bool> signInWithGoogle() async {
    if (GradeFlowExistingProjectPreview.syntheticOnly) return false;
    _isLoading = true;
    notifyListeners();

    if (!FirebaseService.isAvailable) {
      _isLoading = false;
      notifyListeners();
      return false;
    }

    try {
      // Web: use Firebase Auth popup/redirect flow.
      // This avoids brittle manual OAuth client-id wiring and is the most
      // reliable way to do Google sign-in for Firebase on Flutter web.
      if (kIsWeb) {
        // Also request Drive scope so Google Drive features work immediately
        // after Google login (one consent instead of a separate “connect Drive”).
        final provider = fb.GoogleAuthProvider()
          ..addScope('email')
          ..addScope('profile')
          ..addScope('https://www.googleapis.com/auth/drive.readonly');
        final cred = await fb.FirebaseAuth.instance.signInWithPopup(provider);
        final u = cred.user;
        if (u == null) {
          _isLoading = false;
          notifyListeners();
          return false;
        }

        final authCred = cred.credential;
        if (authCred is fb.OAuthCredential) {
          final accessToken = authCred.accessToken;
          if (accessToken != null && accessToken.isNotEmpty) {
            (_googleAuth ??= GoogleAuthService()).cacheWebTokens(
              accessToken: accessToken,
              idToken: authCred.idToken,
            );
          }
        }

        _currentUser = _userFromFirebase(u);
        await RepositoryFactory.initialize(userId: u.uid);
        if (!PlannerV2StagingSafety.authenticatedV2Mode) {
          await MigrationService.maybeMigrateLocalToFirestore(userId: u.uid);
        }

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
            _currentUserKey, json.encode(_currentUser!.toJson()));

        _isLoading = false;
        notifyListeners();
        return true;
      }

      final googleAuth = _googleAuth ?? GoogleAuthService();
      final result =
          await googleAuth.ensureAccessTokenDetailed(interactive: true);
      if (!result.ok) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
      if (!result.hasIdToken) {
        debugPrint(
            'Google sign-in did not return an idToken; cannot sign into FirebaseAuth.');
        _isLoading = false;
        notifyListeners();
        return false;
      }

      final credential = fb.GoogleAuthProvider.credential(
        accessToken: result.accessToken,
        idToken: result.idToken,
      );
      final cred =
          await fb.FirebaseAuth.instance.signInWithCredential(credential);

      final u = cred.user;
      if (u == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }

      _currentUser = _userFromFirebase(u);
      await RepositoryFactory.initialize(userId: u.uid);
      if (!PlannerV2StagingSafety.authenticatedV2Mode) {
        await MigrationService.maybeMigrateLocalToFirestore(userId: u.uid);
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _currentUserKey, json.encode(_currentUser!.toJson()));

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Google sign-in failed: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> login(String email, String password) async {
    _lastErrorMessage = null;
    _isLoading = true;
    notifyListeners();

    try {
      // The only local login allowed in an existing-project preview is the
      // explicitly requested synthetic demo teacher. It NEVER uses Firestore
      // and cannot be used to bypass Firebase for real teacher accounts.
      final previewDemo = GradeFlowExistingProjectPreview.isSyntheticDemoLogin(
        email: email,
        password: password,
      );
      if (previewDemo && FirebaseService.isAvailable &&
          fb.FirebaseAuth.instance.currentUser != null) {
        await fb.FirebaseAuth.instance.signOut();
      }

      // Prefer Firebase Auth for all real teachers, including on previews.
      if (FirebaseService.isAvailable && !previewDemo) {
        try {
          final cred = await fb.FirebaseAuth.instance
              .signInWithEmailAndPassword(
                  email: email.trim(), password: password);
          final u = cred.user;
          if (u != null) {
            _currentUser = _userFromFirebase(u);
            await RepositoryFactory.initialize(userId: u.uid);
            if (!PlannerV2StagingSafety.authenticatedV2Mode) {
              await MigrationService.maybeMigrateLocalToFirestore(userId: u.uid);
            }

            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
                _currentUserKey, json.encode(_currentUser!.toJson()));

            _isLoading = false;
            notifyListeners();
            return true;
          }
        } on fb.FirebaseAuthException catch (e) {
          // Authentication failures must never authorize a cached local profile.
          _lastErrorMessage = friendlyFirebaseAuthError(e);
          debugPrint('Firebase email/password login failed: ${e.code}');
        } catch (e) {
          // Authentication failures must never authorize a cached local profile.
          _lastErrorMessage = 'Login failed. Please check your credentials.';
          debugPrint('Firebase email/password login failed: $e');
        }
      }

      // Local profiles have no password verifier. Only the explicit preview
      // demo credentials can authorize a local session.
      if (!previewDemo) {
        _isLoading = false;
        notifyListeners();
        return false;
      }

      // Local-only account login (demo/offline mode).
      RepositoryFactory.useLocal();

      final prefs = await SharedPreferences.getInstance();
      final usersJson = prefs.getString(_usersKey);

      if (usersJson != null) {
        final List<dynamic> usersList = json.decode(usersJson) as List;
        final userMap = usersList.firstWhere(
          (u) => (u as Map<String, dynamic>)['email'] == 'teacher@demo.com' &&
              u['userId'] == 'demo-teacher-1',
          orElse: () => null,
        );

        if (userMap != null) {
          _currentUser = User.fromJson(userMap as Map<String, dynamic>);
          await prefs.setString(
              _currentUserKey, json.encode(_currentUser!.toJson()));
          _isLoading = false;
          notifyListeners();
          return true;
        }
      }

      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      debugPrint('Login failed: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> register(
    String email,
    String fullName,
    String? schoolName, {
    String? password,
  }) async {
    _lastErrorMessage = null;
    final trimmedEmail = email.trim();
    final trimmedName = fullName.trim();

    if (trimmedEmail.isEmpty) {
      _lastErrorMessage = 'Please enter your email address.';
      return false;
    }

    // When Firebase Auth is available, create a real authenticated account and
    // never fall back to a local-only profile.
    if (FirebaseService.isAvailable) {
      final rawPassword = password ?? '';
      if (rawPassword.length < 6) {
        _lastErrorMessage = 'Password must be at least 6 characters.';
        notifyListeners();
        return false;
      }

      _isLoading = true;
      notifyListeners();

      try {
        final cred = await fb.FirebaseAuth.instance
            .createUserWithEmailAndPassword(
          email: trimmedEmail,
          password: rawPassword,
        );
        final createdUser = cred.user;
        if (createdUser == null) {
          _lastErrorMessage = 'Account creation failed. Please try again.';
          _isLoading = false;
          notifyListeners();
          return false;
        }

        fb.User u = createdUser;
        if (trimmedName.isNotEmpty) {
          try {
            await u.updateDisplayName(trimmedName);
            await u.reload();
            u = fb.FirebaseAuth.instance.currentUser ?? u;
          } catch (e) {
            debugPrint('Failed to set Firebase displayName on sign-up: $e');
          }
        }

        _currentUser = _userFromFirebase(
          u,
          fullNameOverride: trimmedName,
          schoolName: schoolName,
        );
        await RepositoryFactory.initialize(userId: u.uid);

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
            _currentUserKey, json.encode(_currentUser!.toJson()));

        _isLoading = false;
        notifyListeners();
        return true;
      } on fb.FirebaseAuthException catch (e) {
        _lastErrorMessage = friendlyFirebaseAuthError(e);
        debugPrint('Firebase registration failed: ${e.code}');
        _isLoading = false;
        notifyListeners();
        return false;
      } catch (e) {
        _lastErrorMessage = 'Account creation failed. Please try again.';
        debugPrint('Firebase registration failed: $e');
        _isLoading = false;
        notifyListeners();
        return false;
      }
    }

    // The local-only registration path is not allowed to create demo users
    // in authenticated V2 / staging deployments.
    if (PlannerV2StagingSafety.authenticatedV2Mode) {
      _lastErrorMessage = 'Account creation requires an active sign-in connection.';
      notifyListeners();
      return false;
    }
    _isLoading = true;
    notifyListeners();

    try {
      // Local-only account creation (demo/offline mode).
      RepositoryFactory.useLocal();

      final prefs = await SharedPreferences.getInstance();
      final usersJson = prefs.getString(_usersKey);
      List<Map<String, dynamic>> usersList = [];

      if (usersJson != null) {
        usersList =
            (json.decode(usersJson) as List).cast<Map<String, dynamic>>();

        if (usersList.any((u) => u['email'] == trimmedEmail)) {
          _lastErrorMessage = 'An account with this email already exists.';
          _isLoading = false;
          notifyListeners();
          return false;
        }
      }

      final now = DateTime.now();
      final newUser = User(
        userId: const Uuid().v4(),
        email: trimmedEmail,
        fullName: trimmedName.isEmpty ? trimmedEmail : trimmedName,
        schoolName: schoolName,
        createdAt: now,
        updatedAt: now,
      );

      usersList.add(newUser.toJson());
      await prefs.setString(_usersKey, json.encode(usersList));

      _currentUser = newUser;
      await prefs.setString(
          _currentUserKey, json.encode(_currentUser!.toJson()));

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Registration failed: $e');
      _lastErrorMessage = 'Account creation failed. Please try another email.';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> sendPasswordResetEmail(String email) async {
    _lastErrorMessage = null;
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) {
      _lastErrorMessage = 'Enter your email address first to reset your password.';
      notifyListeners();
      return false;
    }
    if (!FirebaseService.isAvailable) {
      _lastErrorMessage = 'Password reset requires a live Firebase connection.';
      notifyListeners();
      return false;
    }
    try {
      await fb.FirebaseAuth.instance
          .sendPasswordResetEmail(email: trimmedEmail);
      return true;
    } on fb.FirebaseAuthException catch (e) {
      _lastErrorMessage = friendlyFirebaseAuthError(e);
      debugPrint('Password reset failed: ${e.code}');
      notifyListeners();
      return false;
    } catch (e) {
      _lastErrorMessage = 'Unable to send password reset email right now.';
      debugPrint('Password reset failed: $e');
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _isLoading = true;
    // Clear the active user and notify listeners first so auth-scoped
    // Firestore stream subscriptions cancel before credentials are revoked.
    _currentUser = null;
    notifyListeners();

    try {
      if (FirebaseService.isAvailable) {
        try {
          await fb.FirebaseAuth.instance.signOut();
        } catch (e) {
          debugPrint('Firebase signOut failed: $e');
        }
      }

      try {
        await _googleAuth?.signOut();
      } catch (_) {
        // Ignore
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_currentUserKey);
      RepositoryFactory.useLocal();
    } catch (e) {
      debugPrint('Logout failed: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateCurrentUser(User updated) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Update current user cache
      _currentUser = updated;
      await prefs.setString(_currentUserKey, json.encode(updated.toJson()));

      // Update the users list entry
      final usersJson = prefs.getString(_usersKey);
      if (usersJson != null) {
        final List<dynamic> list = json.decode(usersJson) as List<dynamic>;
        final idx = list.indexWhere(
            (u) => (u as Map<String, dynamic>)['userId'] == updated.userId);
        if (idx != -1) {
          list[idx] = updated.toJson();
          await prefs.setString(_usersKey, json.encode(list));
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to update current user: $e');
    }
  }

  Future<void> seedDemoUser() async {
    if (!demoLoginAvailable) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final usersJson = prefs.getString(_usersKey);

      final users = usersJson == null
          ? <dynamic>[]
          : json.decode(usersJson) as List<dynamic>;
      final hasDemo = users.any((entry) =>
          entry is Map && entry['userId'] == 'demo-teacher-1' &&
          entry['email'] == 'teacher@demo.com');
      if (!hasDemo) {
        final demoUser = User(
          userId: 'demo-teacher-1',
          email: 'teacher@demo.com',
          fullName: 'Demo Teacher',
          schoolName: 'Riverside High School',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        await prefs.setString(_usersKey, json.encode([...users, demoUser.toJson()]));
        debugPrint('Demo user seeded successfully');
      }
    } catch (e) {
      debugPrint('Failed to seed demo user: $e');
    }
  }
}
