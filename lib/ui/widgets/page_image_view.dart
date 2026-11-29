import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../page_image.dart';

/// Draws a [PageImage] through its own clone of the image handle, so the
/// loader can dispose the page the moment it leaves the window without a
/// widget ever painting a disposed image. The bitmap is freed when both
/// handles are gone.
class PageImageView extends StatefulWidget {
  const PageImageView({
    super.key,
    required this.page,
    this.fit = BoxFit.contain,
  });

  final PageImage page;
  final BoxFit fit;

  @override
  State<PageImageView> createState() => _PageImageViewState();
}

class _PageImageViewState extends State<PageImageView> {
  late ui.Image _handle = widget.page.image.clone();

  @override
  void didUpdateWidget(PageImageView old) {
    super.didUpdateWidget(old);
    if (!_handle.isCloneOf(widget.page.image)) {
      _handle.dispose();
      _handle = widget.page.image.clone();
    }
  }

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawImage(
      image: _handle,
      fit: widget.fit,
      filterQuality: FilterQuality.medium,
    );
  }
}

/// Shown while a page is loading, or when it failed.
class PagePlaceholder extends StatelessWidget {
  const PagePlaceholder({super.key, this.error, this.onRetry});

  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF1C1C1C),
      child: Center(
        child: error == null
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white38,
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 40,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '这一页无法显示',
                    style: TextStyle(color: Colors.white54),
                  ),
                  if (onRetry != null)
                    TextButton(onPressed: onRetry, child: const Text('重试')),
                ],
              ),
      ),
    );
  }
}
