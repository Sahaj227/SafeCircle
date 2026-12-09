import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/models/location_data.dart';
import '../../location/services/location_service.dart';
import '../data/emergency_error.dart';
import '../data/emergency_lifecycle_repository.dart';
import '../data/emergency_repository.dart';
import '../models/emergency_incident_details.dart';

typedef RequestIdGenerator = String Function();

class EmergencyController extends ChangeNotifier {
  EmergencyController({
    required EmergencyRepository emergencyRepository,
    required this._locationService,
    this._escalationDelay = const Duration(seconds: 60),
    this.autoEscalationEnabled = true,
    bool initialLocationConsent = false,
    RequestIdGenerator? requestIdGenerator,
  }) : _repository = emergencyRepository,
       _hasLocationConsent = initialLocationConsent,
       _requestIdGenerator = requestIdGenerator ?? _defaultRequestId;

  final EmergencyRepository _repository;
  final LocationService _locationService;
  final Duration _escalationDelay;
  final bool autoEscalationEnabled;
  final RequestIdGenerator _requestIdGenerator;

  bool _hasLocationConsent;
  bool _isDiscreetMode = false;
  bool _isLoading = false;
  bool _isSubmitting = false;
  bool _isMutating = false;
  String? _pendingRequestId;
  EmergencyIncidentDetails? _activeIncident;
  String? _errorMessage;
  EmergencyFailureCode? _errorCode;
  int? _escalationSecondsRemaining;

  StreamSubscription<EmergencyIncidentDetails>? _detailsSubscription;
  StreamSubscription<dynamic>? _incidentSubscription;
  Timer? _escalationTimer;

  bool get hasLocationConsent => _hasLocationConsent;
  bool get isDiscreetMode => _isDiscreetMode;
  bool get isLoading => _isLoading;
  bool get isSubmitting => _isSubmitting;
  bool get isMutating => _isMutating;
  String? get pendingRequestId => _pendingRequestId;
  EmergencyIncidentDetails? get activeIncident => _activeIncident;
  String? get errorMessage => _errorMessage;
  EmergencyFailureCode? get errorCode => _errorCode;
  int? get escalationSecondsRemaining => _escalationSecondsRemaining;
  bool get hasActiveIncident => _activeIncident != null;

  EmergencyLifecycleRepository? get _lifecycleRepository {
    final repo = _repository;
    return repo is EmergencyLifecycleRepository ? repo : null;
  }

  void setLocationConsent(bool granted) {
    if (_hasLocationConsent == granted) return;
    _hasLocationConsent = granted;
    if (granted && _errorCode == EmergencyFailureCode.consentRequired) {
      clearError();
    } else {
      notifyListeners();
    }
  }

  void toggleDiscreetMode([bool? enabled]) {
    final next = enabled ?? !_isDiscreetMode;
    if (_isDiscreetMode == next) return;
    _isDiscreetMode = next;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null && _errorCode == null) return;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();
  }

  /// Triggers an SOS incident. Retries preserve the same `requestId` until
  /// submission succeeds or [resetSession] is called.
  Future<void> triggerSos() async {
    if (_isSubmitting) return;

    if (!_hasLocationConsent) {
      _setError(
        EmergencyFailureCode.consentRequired,
        'Location sharing consent is required before sending an SOS.',
      );
      return;
    }

    _pendingRequestId ??= _requestIdGenerator();
    _isSubmitting = true;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();

    try {
      final LocationData location;
      try {
        location = await _locationService.getCurrentLocation();
      } catch (e) {
        throw EmergencyFailure(
          EmergencyFailureCode.locationUnavailable,
          'Unable to capture current location: $e',
        );
      }

      final created = await _repository.createIncident(
        requestId: _pendingRequestId!,
        location: location,
      );

      _pendingRequestId = null;
      await _bindIncident(created.id, initialFallback: created);
    } on EmergencyFailure catch (failure) {
      _setError(failure.code, failure.message);
    } catch (e) {
      _setError(
        EmergencyFailureCode.unknown,
        'Unable to submit SOS alert: $e',
      );
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  /// Loads and subscribes to an existing incident by ID.
  Future<void> loadIncident(String incidentId) async {
    _isLoading = true;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();

    try {
      await _bindIncident(incidentId);
    } on EmergencyFailure catch (failure) {
      _setError(failure.code, failure.message);
    } catch (e) {
      _setError(
        EmergencyFailureCode.unknown,
        'Unable to load incident: $e',
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> triggerEscalation({String? reason}) async {
    final current = _activeIncident;
    final lifecycleRepo = _lifecycleRepository;
    if (current == null || lifecycleRepo == null || _isMutating) return;

    _isMutating = true;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();

    try {
      final updated = await lifecycleRepo.triggerEscalation(
        current.incident.id,
        reason: reason,
      );
      _applyDetails(
        updated.events.isEmpty && current.events.isNotEmpty
            ? updated.copyWith(events: current.events)
            : updated,
      );
    } on EmergencyFailure catch (failure) {
      _setError(failure.code, failure.message);
    } catch (e) {
      _setError(
        EmergencyFailureCode.unknown,
        'Unable to escalate SOS alert: $e',
      );
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  Future<void> resolveIncident() async {
    final current = _activeIncident;
    if (current == null || _isMutating) return;

    _isMutating = true;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();

    try {
      await _repository.resolveIncident(current.incident.id);
      if (_lifecycleRepository != null) {
        final refreshed = await _lifecycleRepository!.getIncidentDetails(
          current.incident.id,
        );
        _applyDetails(refreshed);
      }
    } on EmergencyFailure catch (failure) {
      _setError(failure.code, failure.message);
    } catch (e) {
      _setError(
        EmergencyFailureCode.unknown,
        'Unable to resolve incident: $e',
      );
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  Future<void> closeIncident({String? closureReason}) async {
    final current = _activeIncident;
    final lifecycleRepo = _lifecycleRepository;
    if (current == null || lifecycleRepo == null || _isMutating) return;

    _isMutating = true;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();

    try {
      await lifecycleRepo.closeIncident(
        current.incident.id,
        closureReason: closureReason,
      );
      final refreshed = await lifecycleRepo.getIncidentDetails(
        current.incident.id,
      );
      _applyDetails(refreshed);
    } on EmergencyFailure catch (failure) {
      _setError(failure.code, failure.message);
    } catch (e) {
      _setError(
        EmergencyFailureCode.unknown,
        'Unable to close incident: $e',
      );
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  /// Clears a closed incident from the active view so a new SOS can be started.
  void resetSession() {
    _cancelSubscriptions();
    _stopEscalationTimer();
    _activeIncident = null;
    _pendingRequestId = null;
    _errorMessage = null;
    _errorCode = null;
    notifyListeners();
  }

  Future<void> _bindIncident(
    String incidentId, {
    dynamic initialFallback,
  }) async {
    await _cancelSubscriptions();

    final lifecycleRepo = _lifecycleRepository;
    if (lifecycleRepo != null) {
      final details = await lifecycleRepo.getIncidentDetails(incidentId);
      _applyDetails(details);
      _detailsSubscription = lifecycleRepo
          .watchIncidentDetails(incidentId)
          .listen(
            _applyDetails,
            onError: (Object error) {
              if (error is EmergencyFailure) {
                _setError(error.code, error.message);
              } else {
                _setError(
                  EmergencyFailureCode.unknown,
                  'Live status update failed: $error',
                );
              }
            },
          );
      return;
    }

    if (initialFallback != null) {
      _applyDetails(
        EmergencyLifecycleRepository.fallbackDetails(initialFallback),
      );
    }
    _incidentSubscription = _repository
        .watchIncident(incidentId)
        .listen(
          (incident) {
            _applyDetails(
              EmergencyLifecycleRepository.fallbackDetails(incident),
            );
          },
          onError: (Object error) {
            if (error is EmergencyFailure) {
              _setError(error.code, error.message);
            } else {
              _setError(
                EmergencyFailureCode.unknown,
                'Live status update failed: $error',
              );
            }
          },
        );
  }

  void _applyDetails(EmergencyIncidentDetails details) {
    _activeIncident = details;
    if (details.lifecycleState.isEscalatable &&
        autoEscalationEnabled &&
        _lifecycleRepository != null) {
      _ensureEscalationTimer();
    } else {
      _stopEscalationTimer();
    }
    notifyListeners();
  }

  void _ensureEscalationTimer() {
    if (_escalationTimer != null) return;
    final totalSeconds = _escalationDelay.inSeconds;
    if (totalSeconds <= 0) return;

    _escalationSecondsRemaining = totalSeconds;
    _escalationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final current = _activeIncident;
      if (current == null || !current.lifecycleState.isEscalatable) {
        _stopEscalationTimer();
        notifyListeners();
        return;
      }

      final remaining = (_escalationSecondsRemaining ?? 0) - 1;
      if (remaining <= 0) {
        _stopEscalationTimer();
        notifyListeners();
        unawaited(
          triggerEscalation(
            reason: 'Automatic escalation: no acknowledgement within window',
          ),
        );
      } else {
        _escalationSecondsRemaining = remaining;
        notifyListeners();
      }
    });
  }

  void _stopEscalationTimer() {
    _escalationTimer?.cancel();
    _escalationTimer = null;
    _escalationSecondsRemaining = null;
  }

  Future<void> _cancelSubscriptions() async {
    await _detailsSubscription?.cancel();
    _detailsSubscription = null;
    await _incidentSubscription?.cancel();
    _incidentSubscription = null;
  }

  void _setError(EmergencyFailureCode code, String message) {
    _errorCode = code;
    _errorMessage = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _stopEscalationTimer();
    _detailsSubscription?.cancel();
    _incidentSubscription?.cancel();
    super.dispose();
  }

  static String _defaultRequestId() {
    final micro = DateTime.now().toUtc().microsecondsSinceEpoch;
    return 'sos-$micro';
  }
}
