## User requirements

- As a user, I want first use of My picks to open a recipe chooser, so that I can quickly start planning meals.
- As a user, I want a fixed, centered Show N recipes action while choosing, so that I can see the result and finish without scrolling back to the top.
- As a user, I want to view, edit, or replace my picks, so that returning to My picks shows my current set and starting a new plan clears it in one step.
- As a user, I want Favorites to stay separate from My picks, while recipe labels can scope My picks, so that I can choose from a category such as Beef or Chicken.
- As a user, I want checkboxes only while choosing recipes, so that the My picks list reads like a normal recipe list.
- As a user, I want this selection to be temporary, so that I can make a focused list without creating or managing a saved collection.

Assumptions: The filter menu offers All recipes, Favorites, and My picks. The first time, My picks opens an empty chooser. With an existing set, My picks shows those recipes as a normal list. Edit picks opens the full candidate list with current picks checked. Start new picks opens an empty chooser while preserving the current picks until the new set is shown. Cancel returns to the previous set. The centered Show N recipes action commits the draft and displays the chosen recipes without selection controls. Favorites is exclusive with My picks and recipe-label filters. Entering the chooser preserves selected recipe-label filters. Those labels scope candidates and combine with committed picks when My picks is shown. The top X clears active labels, Favorites, and My picks while preserving committed picks. Search clears when entering Favorites or My picks. The chooser uses an inline navigation title to reduce top spacing.

## Architecture and data model

This is a SwiftUI state and presentation change centered on `RecipeBrowserView` and `DinnerIdeasLayoutView` in `ios/Cookbook/CookbookApp.swift`. Keep committed pick IDs, draft IDs, editor mode, and applied mode in view-local transient state. While choosing, show checkboxes, Cancel, and a fixed centered Show N recipes action beneath an inline navigation title. Cancel discards the draft and restores the committed set. Showing commits the draft and displays only those recipes as ordinary navigable tiles. The filter menu offers My picks, Edit picks, and Start new picks once a set exists. Start new picks clears only the draft, so Cancel can restore the previous set. Show a top X beside Filters whenever active user filters exist. It clears active filters without deleting committed picks. Do not add a SwiftData entity, preference, catalog field, or migration. Keep Favorites exclusive with My picks and labels. Preserve label filters when entering the chooser so they scope candidates and continue combining with committed picks. The browser owns canonical filtering and ordering, then applies committed IDs only while My picks is active to derive portrait and landscape recipe lists. An applied empty set remains distinct from inactive/all and shows useful empty-state text. Reconcile committed and draft IDs against available recipe IDs when recipes are deleted or become unavailable.

## Basic test cases

- Open the Recipes filter menu and verify Favorites cannot combine with My picks or recipe-label filters.
- On first use, choose My picks and verify the empty chooser appears with a fixed centered Show N recipes button.
- Select a label such as Beef or Chicken before opening the chooser and verify candidates are limited to that label. Show a subset and verify the label and picked IDs scope portrait and landscape.
- Choose Edit picks and verify the full candidate list appears with committed picks checked. Change a pick and Cancel, then verify the prior list is restored.
- Start new picks and verify the chooser is empty. Cancel and verify the previous picks return. Start new picks again, choose a different set, and tap Show N recipes to replace the old set.
- Verify My picks shows only committed recipes without checkboxes after leaving the view and returning. Check that the inline chooser title leaves room at the top and the centered action stays pinned while scrolling.
- Show a subset while scrolled down and verify the portrait list returns to its top. Landscape shows the same subset, and paging stays within it.
- Choose All recipes or tap X to leave My picks without deleting the committed set. Reopen My picks and verify the subset returns.
- Verify Show 0 recipes creates an explicit empty My picks state. Edit picks can add recipes, and the top X clears the active filter and badge.
- Delete or otherwise make a picked recipe unavailable, then verify it is excluded and landscape navigation recovers to a remaining recipe or the empty state.
- Leave and reopen the Recipes browser. Verify temporary state resets and no saved collection or persistent filter was created.
- Verify portrait browsing, recipe detail navigation, Favorites, and existing landscape Let’s Eat controls.

## High-level implementation details

1. Keep Favorites exclusive from My picks and recipe labels. Preserve selected labels when entering the chooser so they scope candidate recipes and the applied set.
2. Keep committed picks separate from draft picks. Edit picks starts with committed IDs, Start new picks starts empty, Cancel restores committed picks, and Show N recipes replaces the committed IDs.
3. While choosing, show checkboxes and the fixed centered Show N recipes action. While viewing My picks, show only committed recipes as ordinary navigable tiles.
4. Keep editor state, applied mode, and pick IDs temporary until the browser view is left. An applied empty set displays a useful empty state. Reset temporary state when the browser view is left.
5. Preserve recipe ordering, landscape paging, selection reconciliation, and the dinner action. Since navigation controls are hidden in landscape, users return to portrait to edit picks or recover from an empty set.
6. Walk through first use, edit/cancel, start new/cancel, replace, reenter My picks, combined filters, rotation, paging, state reset, accessibility, and landscape controls in the simulator. Follow the repository’s required `make sim-build` followed by `make phone-deploy` workflow after each iOS code change.
