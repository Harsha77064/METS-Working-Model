import 'package:material_ui/material_ui.dart';

import '../services/resource.dart';
import '../theme/app_theme.dart';

/// Shows a [Resource]: a spinner while it loads, a message with a
/// "Try again" button if it fails, and [builder]'s widgets once the data is
/// there. It starts loading by itself if nothing was loaded yet.
///
/// [compact] = a small version for one card inside a screen.
class ResourceView<T> extends StatefulWidget {
  const ResourceView({
    super.key,
    required this.resource,
    required this.builder,
    this.compact = false,
  });

  final Resource<T> resource;
  final Widget Function(BuildContext context, T data) builder;
  final bool compact;

  @override
  State<ResourceView<T>> createState() => _ResourceViewState<T>();
}

class _ResourceViewState<T> extends State<ResourceView<T>> {
  @override
  void initState() {
    super.initState();
    _loadIfNeeded();
  }

  @override
  void didUpdateWidget(ResourceView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resource != widget.resource) _loadIfNeeded();
  }

  /// Waits until the screen is drawn, because a widget may not change data
  /// that other widgets are drawing at the same moment.
  void _loadIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final r = widget.resource;
      if (mounted && !r.hasData && !r.isLoading && r.error == null) r.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.resource,
      builder: (context, _) {
        final r = widget.resource;
        if (r.hasData) return widget.builder(context, r.data);
        if (r.error != null && !r.isLoading) {
          return ErrorPanel(
            message: r.error!,
            onRetry: r.load,
            compact: widget.compact,
          );
        }
        return LoadingPanel(compact: widget.compact);
      },
    );
  }
}

class LoadingPanel extends StatelessWidget {
  const LoadingPanel({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(compact ? 16 : 48),
      child: const Center(child: CircularProgressIndicator()),
    );
  }
}

/// The error message and a "Try again" button.
class ErrorPanel extends StatelessWidget {
  const ErrorPanel({
    super.key,
    required this.message,
    required this.onRetry,
    this.compact = false,
  });

  final String message;
  final VoidCallback onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final retry = OutlinedButton.icon(
      onPressed: onRetry,
      icon: const Icon(Icons.refresh, size: 18),
      label: const Text('Try again'),
    );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          spacing: 12,
          children: [
            const Icon(Icons.cloud_off, color: AppColors.correction),
            Expanded(child: Text(message)),
            retry,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const Icon(Icons.cloud_off, size: 40, color: AppColors.correction),
          Text(message, textAlign: TextAlign.center),
          retry,
        ],
      ),
    );
  }
}

/// For pull-to-refresh: reloads [resources] and shows a message if any of
/// them failed. The old data stays on screen.
Future<void> refreshAll(
  BuildContext context,
  List<Resource<Object?>> resources,
) async {
  final messenger = ScaffoldMessenger.of(context);
  await Future.wait([for (final r in resources) r.load()]);
  final error = resources.map((r) => r.error).nonNulls.firstOrNull;
  if (error != null) {
    messenger.showSnackBar(SnackBar(content: Text(error)));
  }
}
