import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/models/personal_link_library.dart';

class LinkLibraryConflict implements Exception {
  const LinkLibraryConflict();
  @override
  String toString() =>
      'Your links changed on another device. Reload the library before trying again.';
}

abstract class PersonalLinkStore {
  Future<PersonalLinkLibrary> load(String owner);
  Future<PersonalLinkLibrary> save(String owner, PersonalLinkLibrary next);
}

/// Uses the existing owner-only /users/{uid}/** rule. No new rule or bucket.
class FirestorePersonalLinkStore implements PersonalLinkStore {
  void _check(String owner) {
    if (FirebaseAuth.instance.currentUser?.uid != owner)
      throw StateError('Account changed. Sign in again.');
  }

  DocumentReference<Map<String, dynamic>> _doc(String owner) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(owner)
          .collection('personalLinks')
          .doc('library');
  @override
  Future<PersonalLinkLibrary> load(String owner) async {
    _check(owner);
    final snap = await _doc(owner).get(const GetOptions(source: Source.server));
    _check(owner);
    return snap.exists
        ? PersonalLinkLibrary.fromJson(snap.data()!, owner)
        : PersonalLinkLibrary.initial();
  }

  @override
  Future<PersonalLinkLibrary> save(
      String owner, PersonalLinkLibrary next) async {
    _check(owner);
    next.validate(owner);
    return FirebaseFirestore.instance.runTransaction((tx) async {
      _check(owner);
      final doc = _doc(owner), snap = await tx.get(_doc(owner));
      final old = snap.exists
          ? PersonalLinkLibrary.fromJson(snap.data()!, owner)
          : PersonalLinkLibrary.initial();
      if (old.revision != next.revision) throw const LinkLibraryConflict();
      final saved = next.copy(revision: next.revision + 1);
      _check(owner);
      tx.set(doc, saved.toJson(owner));
      return saved;
    });
  }
}

/// Explicit synthetic/local preview only; cloud failures never fall back here.
class LocalPersonalLinkStore implements PersonalLinkStore {
  String _key(String owner) => 'personal_links_v1:$owner';
  @override
  Future<PersonalLinkLibrary> load(String owner) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(owner));
    return raw == null
        ? PersonalLinkLibrary.initial()
        : PersonalLinkLibrary.fromJson(
            jsonDecode(raw) as Map<String, dynamic>, owner);
  }

  @override
  Future<PersonalLinkLibrary> save(
      String owner, PersonalLinkLibrary next) async {
    next.validate(owner);
    final prefs = await SharedPreferences.getInstance();
    final old = await load(owner);
    if (old.revision != next.revision) throw const LinkLibraryConflict();
    final saved = next.copy(revision: next.revision + 1);
    if (!await prefs.setString(_key(owner), jsonEncode(saved.toJson(owner)))) {
      await prefs.reload();
      throw StateError('Links could not be saved.');
    }
    return saved;
  }
}
