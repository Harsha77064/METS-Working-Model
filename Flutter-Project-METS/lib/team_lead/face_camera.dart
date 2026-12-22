import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'face_photo.dart' if (dart.library.js_interop) 'face_photo_web.dart';
import 'ui.dart';

class FaceCamera extends StatefulWidget {
  const FaceCamera({
    super.key,
    this.onPhotoChanged,
    this.capturedLabel = 'Photo captured for this screen.',
  });
  final ValueChanged<Uint8List?>? onPhotoChanged;
  final String capturedLabel;

  @override
  State<FaceCamera> createState() => _FaceCameraState();
}

class _FaceCameraState extends State<FaceCamera> with WidgetsBindingObserver {
  CameraController? _controller;
  Future<void>? _closing;
  Uint8List? _photo;
  String? _error;
  bool _busy = false;
  int _cameraRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraRequest++;
    unawaited(_closeCamera());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached) {
      return;
    }
    _cameraRequest++;
    if (_controller != null) {
      setState(() => unawaited(_closeCamera()));
    }
  }

  Future<void> _closeCamera() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) _closing = _disposeCamera(controller);
    await _closing;
  }

  Future<void> _disposeCamera(CameraController controller) async {
    try {
      await controller.dispose();
    } on CameraException {
      // The operating system may already have disconnected the camera.
    }
  }

  Future<void> _openCamera() async {
    final request = ++_cameraRequest;
    setState(() {
      _busy = true;
      _error = null;
    });

    CameraController? candidate;
    try {
      await _closing;
      if (!mounted || request != _cameraRequest) return;
      final cameras = await availableCameras();
      if (!mounted || request != _cameraRequest) return;
      if (cameras.isEmpty) {
        setState(() => _error = 'No camera was found on this device.');
        return;
      }
      final frontCamera = cameras
          .where((camera) => camera.lensDirection == CameraLensDirection.front)
          .firstOrNull;
      candidate = CameraController(
        frontCamera ?? cameras.first,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await candidate.initialize();
      if (!mounted || request != _cameraRequest) return;
      setState(() {
        _controller = candidate;
        _photo = null;
      });
      widget.onPhotoChanged?.call(null);
      candidate = null;
    } on CameraException catch (error) {
      if (mounted && request == _cameraRequest) {
        setState(() => _error = _cameraError(error));
      }
    } on MissingPluginException {
      if (mounted && request == _cameraRequest) {
        setState(
          () => _error = 'Camera access is unavailable on this platform.',
        );
      }
    } finally {
      if (candidate != null) await _disposeCamera(candidate);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (_busy || controller == null) return;
    final request = _cameraRequest;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picture = await controller.takePicture();
      final Uint8List bytes;
      try {
        bytes = await picture.readAsBytes();
      } finally {
        await releaseTemporaryPhoto(picture.path);
      }
      if (!mounted || request != _cameraRequest) return;
      final closing = _closeCamera();
      setState(() => _photo = bytes);
      widget.onPhotoChanged?.call(bytes);
      await closing;
    } on CameraException catch (error) {
      if (mounted && request == _cameraRequest) {
        setState(() => _error = _cameraError(error));
      }
    } on Exception {
      if (mounted && request == _cameraRequest) {
        setState(
          () => _error = 'The photo could not be read. Try capturing it again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _cameraError(CameraException error) => switch (error.code) {
    'CameraAccessDenied' ||
    'CameraAccessDeniedWithoutPrompt' ||
    'NotAllowedError' => 'Camera permission was denied. Allow camera access for this app and try again.',
    'CameraAccessRestricted' ||
    'permissionRestricted' => 'Camera access is restricted on this device.',
    'cameraNotFound' ||
    'NotFoundError' => 'No camera was found on this device.',
    'cameraNotReadable' || 'NotReadableError' =>
      'The camera could not start. Close other apps using it and try again.',
    'cameraNotSupported' || 'cameraSecurity' => 'Use Chrome on localhost, or open the app over HTTPS to enable the camera.',
    _ => 'The camera could not complete this step. Check access and try again.',
  };

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final photo = _photo;
    return Column(
      children: [
        FaceFrame(
          child: photo != null
              ? Image.memory(photo, fit: BoxFit.cover)
              : controller != null
              ? ValueListenableBuilder<CameraValue>(
                  valueListenable: controller,
                  builder: (context, value, child) {
                    final landscape = switch (value.deviceOrientation) {
                      DeviceOrientation.landscapeLeft ||
                      DeviceOrientation.landscapeRight => true,
                      _ => false,
                    };
                    final aspectRatio = value.aspectRatio;
                    return FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        height: 184,
                        width:
                            184 * (landscape ? aspectRatio : 1 / aspectRatio),
                        child: child,
                      ),
                    );
                  },
                  child: CameraPreview(controller),
                )
              : Center(
                  child: _busy
                      ? const CircularProgressIndicator(color: lightBlue)
                      : const Icon(Icons.face_outlined, size: 92, color: muted),
                ),
        ),
        const SizedBox(height: 10),
        if (photo != null) Caption(widget.capturedLabel),
        if (_error case final error?) ...[
          Semantics(liveRegion: true, child: Caption(error, color: salmon)),
          const SizedBox(height: 7),
        ],
        primary(
          _busy
              ? controller == null
                    ? 'Opening camera…'
                    : 'Capturing photo…'
              : controller != null
              ? 'Capture selfie'
              : photo != null
              ? 'Retake selfie'
              : 'Start camera',
          _busy
              ? null
              : controller == null
              ? _openCamera
              : _capture,
        ),
      ],
    );
  }
}

class FaceFrame extends StatelessWidget {
  const FaceFrame({super.key, required this.child, this.borderColor = line});

  final Widget child;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 192,
      height: 192,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF232937),
        border: Border.all(color: borderColor, width: 4),
      ),
      child: ClipOval(child: SizedBox.expand(child: child)),
    ),
  );
}
