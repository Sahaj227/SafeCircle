import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../emergency/data/emergency_error.dart';
import '../data/responder_repository.dart';
import '../models/responder_incident_summary.dart';

class ResponderController extends ChangeNotifier {
  ResponderController({required this._repository});

  final ResponderRepository _repository;

  bool _isLoading = false;
  bool _isUpdatingStatus = false;
  bool _isMutatingIncident = false;
  ResponderProfile? _profile;
  List<ResponderAssignment> _assignments = const [];
  String? _errorMessage;

  StreamSubscription<ResponderProfile>? _profileSubscription;
  StreamSubscription<List<ResponderAssignment>>? _assignmentsSubscription;

  bool get isLoading => _isLoading;
  bool get isUpdatingStatus => _isUpdatingStatus;
  bool get isMutatingIncident => _isMutatingIncident;
  ResponderProfile? get profile => _profile;
  List<ResponderAssignment> get assignments => _assignments;
  String? get errorMessage => _errorMessage;

  Future<void> initialize() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _cancelSubscriptions();
      _profile = await _repository.getResponderProfile();

      _profileSubscription = _repository.watchResponderProfile().listen(
        (profile) {
          _profile = profile;
          notifyListeners();
        },
        onError: (Object error) => _setError(error),
      );

      _assignmentsSubscription = _repository.watchAssignedIncidents().listen(
        (items) {
          _assignments = items;
          notifyListeners();
        },
        onError: (Object error) => _setError(error),
      );
    } catch (error) {
      _setError(error);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> toggleOptIn(bool optedIn) async {
    if (_isUpdatingStatus) return;
    _isUpdatingStatus = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _profile = await _repository.setOptIn(optedIn: optedIn);
    } catch (error) {
      _setError(error);
    } finally {
      _isUpdatingStatus = false;
      notifyListeners();
    }
  }

  Future<void> toggleAvailability(bool isAvailable) async {
    if (_isUpdatingStatus) return;
    _isUpdatingStatus = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _profile = await _repository.setAvailability(isAvailable: isAvailable);
    } catch (error) {
      _setError(error);
    } finally {
      _isUpdatingStatus = false;
      notifyListeners();
    }
  }

  Future<bool> acknowledgeIncident(String incidentId) async {
    if (_isMutatingIncident) return false;
    _isMutatingIncident = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _repository.acknowledgeIncident(incidentId);
      return true;
    } catch (error) {
      _setError(error);
      return false;
    } finally {
      _isMutatingIncident = false;
      notifyListeners();
    }
  }

  Future<bool> resolveIncident(String incidentId) async {
    if (_isMutatingIncident) return false;
    _isMutatingIncident = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _repository.resolveIncident(incidentId);
      return true;
    } catch (error) {
      _setError(error);
      return false;
    } finally {
      _isMutatingIncident = false;
      notifyListeners();
    }
  }

  ResponderAssignment? findAssignment(String incidentId) {
    for (final item in _assignments) {
      if (item.incident.id == incidentId) return item;
    }
    return null;
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  void _setError(Object error) {
    if (error is EmergencyFailure) {
      _errorMessage = error.message;
    } else {
      _errorMessage = error.toString();
    }
  }

  Future<void> _cancelSubscriptions() async {
    await _profileSubscription?.cancel();
    _profileSubscription = null;
    await _assignmentsSubscription?.cancel();
    _assignmentsSubscription = null;
  }

  @override
  void dispose() {
    _profileSubscription?.cancel();
    _assignmentsSubscription?.cancel();
    super.dispose();
  }
}
