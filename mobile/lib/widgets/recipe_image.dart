import 'package:flutter/material.dart';

/// Shows the photo of a recipe when it has one. The emoji is shown when there is no photo,
/// while the photo is loading, and when it cannot be loaded.
class RecipeImage extends StatelessWidget {
  final String? imageUrl;
  final String emoji;
  final double size;
  final double radius;
  final Color background;

  const RecipeImage({
    super.key,
    required this.imageUrl,
    required this.emoji,
    this.size = 54,
    this.radius = 14,
    this.background = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      color: background,
      alignment: Alignment.center,
      child: Text(emoji, style: TextStyle(fontSize: size * 0.45)),
    );
    final url = imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: (url == null || url.isEmpty)
            ? fallback
            : Image.network(
                url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback,
                loadingBuilder: (context, child, progress) => progress == null ? child : fallback,
              ),
      ),
    );
  }
}
