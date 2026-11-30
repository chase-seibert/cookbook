# Show ratings only in Favorites

## User requirements

- As a user, I want star ratings shown on recipe cards when I use the Favorites filter, so that I can see why recipes are favorites and compare them while browsing.
- As a user, I want those ratings hidden when I browse with other filters or the full cookbook, so that ratings appear only in the Favorites view.

Assume “list view” refers to the existing flat recipe-card grid shown by the Favorites filter, and that the displayed rating is the existing aggregate family rating for a recipe. Use a compact star-and-average label (for example, a filled star and “4.5”); confirm detailed styling during implementation. Do not add individual voter details or change which recipes qualify as favorites.

## Architecture and data model

No material architecture, persistence, or data-model change is required. `RecipeBrowserView` already fetches recipe dinner usages and votes, computes `familyRatingsByRecipeID`, and filters and sorts Favorites using that aggregate. The Favorites branch in `browserContent` shows the flat card grid, while `recipeBrowserCard(_:)` builds the cards used by both Favorites and other browsing layouts. Pass or conditionally render the rating only for Favorites cards, reusing the existing aggregate and keeping standard cards unchanged. No schema migration or catalog regeneration is needed.

## Basic test cases

- Turn on Favorites and confirm each visible card shows its aggregate rating beside a star, while recipe order remains rating-descending with the current title tie-break.
- Verify half-star averages display to at most one decimal place and that multiple votes produce the same average as the recipe detail’s Family Rating section.
- With no vote data, confirm the existing Favorites rule still excludes the recipe; do not show a placeholder rating.
- Turn off Favorites and browse all recipes or apply another supported filter; confirm cards no longer show ratings.
- Combine Favorites with search and confirm matching cards retain their ratings; clear Favorites and confirm the ratings disappear.
- Check that compact cards remain readable at small screen widths and that assistive technology announces the rating clearly.

## High-level implementation details

1. In `ios/Cookbook/CookbookApp.swift`, inspect `recipeBrowserCard(_:)`, `RecipeTile`, and the Favorites branch of `browserContent`. Add a small rating presentation that receives the aggregate for that recipe only when `showingFavorites` is true; preserve the same tile layout and accessibility outside Favorites.
2. Reuse `familyRatingsByRecipeID` for the label instead of recalculating votes per card. Keep the label compact and include an accessibility label/value such as “Family rating, 4.5 out of 5.” Preserve the existing 0.5–5 vote validity and average behavior.
3. Verify Favorites visibility, search combined with Favorites, non-Favorites card appearance, rating formatting, narrow layouts, and accessibility. Build the iOS app with `make sim-build`, wait for completion, then run `make phone-deploy` in a background session and monitor it to completion, as required after iOS code changes. No catalog generation/check is needed unless catalog files or their generator are changed.

The key risk is leaking the rating label into cards outside Favorites because both browsing modes share `recipeBrowserCard(_:)`; keep the condition at that shared card boundary and verify both modes.
