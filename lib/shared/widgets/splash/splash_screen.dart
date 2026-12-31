import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/routing/app_routes.dart';

/// First screen of the app: plays the splash video, then opens the app route.
///
/// It moves on when the video ends and after 3 seconds at most, so a slow or
/// broken video never holds up the start. Coming back to it in the same run
/// skips the video.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

/// Plays the video and makes sure the app route is opened only once.
class _SplashScreenState extends State<SplashScreen> {
  /// Whether the video has already been started since the app was launched.
  static bool _hasPlayedOnce = false;
  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  Timer? _safetyTimer;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();

    if (_hasPlayedOnce) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _navigateSafely();
        }
      });
      return;
    }
    _hasPlayedOnce = true;
    _startSafetyTimer();
    _initializeVideo();
  }

  /// Loads and plays the video, and moves on when it reaches its end.
  ///
  /// A video that takes too long to load is left to the safety timer; any other
  /// error moves on after one second.
  Future<void> _initializeVideo() async {
    try {
      _videoController = VideoPlayerController.asset(
        'assets/splash/splash.mp4',
      );

      await _videoController!.initialize().timeout(const Duration(seconds: 2));

      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
        });

        try {
          await _videoController!.play().timeout(const Duration(seconds: 1));
        } catch (_) {
          // The safety timer moves on when the video does not play.
        }

        _videoController!.addListener(() {
          if (!_hasNavigated &&
              _videoController!.value.position >=
                  _videoController!.value.duration) {
            if (mounted) {
              _navigateSafely();
            }
          }
        });
      }
    } on TimeoutException {
      // The safety timer moves on.
    } catch (e) {
      if (mounted) {
        Future.delayed(const Duration(seconds: 1), () {
          if (mounted) {
            _navigateSafely();
          }
        });
      }
    }
  }

  /// Moves on after 3 seconds, whatever the video is doing.
  void _startSafetyTimer() {
    _safetyTimer?.cancel();
    _safetyTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        _navigateSafely();
      }
    });
  }

  void _navigateSafely() {
    if (_hasNavigated) return;
    _hasNavigated = true;
    _safetyTimer?.cancel();

    if (!mounted) return;
    // AppEntry checks the module and portal access and signs out a session that
    // no longer qualifies. A second check here would race it.
    context.goNamed(AppRoutes.app);
  }

  @override
  void dispose() {
    _videoController?.dispose();
    _safetyTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primaryColor,
      body: Stack(
        children: [
          Positioned.fill(child: Container(color: AppTheme.primaryColor)),

          if (_isVideoInitialized && _videoController != null)
            Positioned.fill(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _videoController!.value.size.width,
                  height: _videoController!.value.size.height,
                  child: VideoPlayer(_videoController!),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
