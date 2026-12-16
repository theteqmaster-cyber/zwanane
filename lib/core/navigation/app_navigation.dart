import 'package:flutter/material.dart';

/// Centralized navigation coordinator for Zwanane.
/// Ensures seamless switching between the top-level MainShell tabs
/// (Okum Dashboard, NUST Academics, Federal Reserve, Qprint, MFlix, MShare, Faith Word, Arcade)
/// and nested pushed routes on both Desktop and Mobile.
class AppNavigation {
  static final ValueNotifier<int> currentTab = ValueNotifier<int>(0);
  static final ValueNotifier<int> nustSubTab = ValueNotifier<int>(0);

  /// Controls whether the hidden upstairs Focus Room curtain is open above the Dashboard.
  static final ValueNotifier<bool> focusRoomOpen = ValueNotifier<bool>(false);

  /// Return to the Main Executive / Okum Dashboard (Index 0) and fold Focus Room upstairs.
  /// Pops any Navigator stack routes if pushed, and updates MainShell tab index.
  static void toHome(BuildContext? context) {
    if (context != null && Navigator.canPop(context)) {
      Navigator.popUntil(context, (route) => route.isFirst);
    }
    focusRoomOpen.value = false;
    currentTab.value = 0;
  }

  /// Slide open the hidden Focus Room Lobby from above the Dashboard.
  static void toFocusRoom(BuildContext? context) {
    if (context != null && Navigator.canPop(context)) {
      Navigator.popUntil(context, (route) => route.isFirst);
    }
    currentTab.value = 0;
    focusRoomOpen.value = true;
  }

  /// Jump to NUST Academics suite (Index 1), optionally selecting a specific sub-tab
  /// (0 = Timio, 1 = Notes, 2 = Library, 3 = Focus, 4 = Courses).
  static void toNust(BuildContext? context, {int? subTab}) {
    if (context != null && Navigator.canPop(context)) {
      Navigator.popUntil(context, (route) => route.isFirst);
    }
    focusRoomOpen.value = false;
    if (subTab != null) {
      nustSubTab.value = subTab;
    }
    currentTab.value = 1;
  }

  /// Jump to any top-level tab by index.
  static void toTab(BuildContext? context, int index) {
    if (context != null && Navigator.canPop(context)) {
      Navigator.popUntil(context, (route) => route.isFirst);
    }
    if (index != 0) {
      focusRoomOpen.value = false;
    }
    currentTab.value = index;
  }
}
