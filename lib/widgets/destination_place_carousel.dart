import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../models/destination_place_suggestion.dart';
import 'network_image_blurred_frame.dart';

const double _photoHeight = 120;

/// Horizontally scrolling cards: photo on top, then name / rating / description /
/// optional Maps link and review snippets. Body scrolls to avoid overflow.
class DestinationPlaceCarousel extends StatelessWidget {
  const DestinationPlaceCarousel({
    super.key,
    required this.places,
    this.onPlaceTap,
    this.onIndexedPlaceTap,
    this.cardWidth = 288,
    this.cardHeight = 380,
  });

  final List<DestinationPlaceSuggestion> places;
  final void Function(DestinationPlaceSuggestion place)? onPlaceTap;

  /// When set, called on tap with list index (e.g. map back to Algolia [Hit]).
  /// Takes precedence over [onPlaceTap].
  final void Function(int index, DestinationPlaceSuggestion place)?
      onIndexedPlaceTap;
  final double cardWidth;
  final double cardHeight;

  @override
  Widget build(BuildContext context) {
    if (places.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        primary: false,
        physics: const BouncingScrollPhysics(),
        clipBehavior: Clip.none,
        padding: const EdgeInsets.only(bottom: 4, right: 8),
        itemCount: places.length,
        separatorBuilder: (context, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final place = places[index];
          return SizedBox(
            width: cardWidth,
            child: Material(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onIndexedPlaceTap != null
                    ? () => onIndexedPlaceTap!(index, place)
                    : onPlaceTap == null
                        ? null
                        : () => onPlaceTap!(place),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PlacePhotoHeader(
                      photoUrl: place.photoUrl,
                      colorScheme: colorScheme,
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              place.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: colorScheme.onSurface,
                                  ),
                            ),
                            if (place.rating != null) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    Icons.star_rounded,
                                    size: 16,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    place.rating!.toStringAsFixed(1),
                                    style:
                                        Theme.of(context).textTheme.labelLarge,
                                  ),
                                  if (place.userRatingsTotal != null)
                                    Text(
                                      ' (${place.userRatingsTotal})',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color:
                                                colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              ),
                            ],
                            if (place.description.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                place.description,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                      height: 1.35,
                                    ),
                              ),
                            ],
                            if (place.routeFromPrevious.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                '前の地点からの行き方',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.primary,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              MarkdownBody(
                                data: place.routeFromPrevious,
                                shrinkWrap: true,
                                selectable: true,
                                styleSheet: MarkdownStyleSheet(
                                  p: Theme.of(context).textTheme.bodySmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                        height: 1.35,
                                      ),
                                ),
                              ),
                            ],
                            if (place.availableTransportation.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                '使える交通手段',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.primary,
                                    ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: place.availableTransportation
                                    .map(
                                      (mode) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          color:
                                              colorScheme.primaryContainer,
                                        ),
                                        child: Text(
                                          mode,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                                color: colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                            if (place.transportTags.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: place.transportTags
                                    .map(
                                      (tag) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(999),
                                          color: colorScheme.surfaceContainerHighest,
                                        ),
                                        child: Text(
                                          tag,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                            if (place.googleMapsUri != null &&
                                place.googleMapsUri!.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                place.googleMapsUri!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                      fontSize: 10,
                                      height: 1.25,
                                    ),
                              ),
                            ],
                            if (place.reviews.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Google Maps reviews',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.outline,
                                    ),
                              ),
                              const SizedBox(height: 6),
                              ...place.reviews.take(2).map(
                                    (r) => Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 6),
                                      child: _ReviewSnippet(review: r),
                                    ),
                                  ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PlacePhotoHeader extends StatelessWidget {
  const _PlacePhotoHeader({
    required this.photoUrl,
    required this.colorScheme,
  });

  final String? photoUrl;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _photoHeight,
      width: double.infinity,
      child: photoUrl != null && photoUrl!.isNotEmpty
          ? NetworkImageBlurredFrame(
              imageUrl: photoUrl!,
              height: _photoHeight,
              width: double.infinity,
              colorScheme: colorScheme,
            )
          : _PhotoPlaceholder(colorScheme),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder(this.colorScheme);

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: 40,
          color: colorScheme.outline,
        ),
      ),
    );
  }
}

class _ReviewSnippet extends StatelessWidget {
  const _ReviewSnippet({required this.review});

  final PlaceReviewSnippet review;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final body = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                review.author.isNotEmpty ? review.author : 'Reviewer',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: body?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            if (review.relativeTime != null)
              Text(
                review.relativeTime!,
                style: body?.copyWith(
                  color: colorScheme.outline,
                  fontSize: 10,
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          review.text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: body?.copyWith(
            color: colorScheme.onSurfaceVariant,
            height: 1.25,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
