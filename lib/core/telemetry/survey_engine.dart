import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../storage/app_storage.dart';

enum SurveyGroup {
  stillness,
  architectsDistraction,
  heavyDoor,
  quietRhythm,
  frontDoor,
  inkAndPage,
  quietRooms,
}

enum SurveyActionType {
  none,
  openNotes,
  openLibrary,
  openQuickQuiz,
  openStudyTracker,
}

class PoeticChoice {
  final String label;
  final String tag;
  final SurveyActionType action;

  const PoeticChoice(
    this.label, {
    required this.tag,
    this.action = SurveyActionType.none,
  });
}

class PoeticPrompt {
  final int id;
  final SurveyGroup group;
  final String question;
  final List<PoeticChoice> choices;

  const PoeticPrompt({
    required this.id,
    required this.group,
    required this.question,
    required this.choices,
  });
}

class SurveyContextSnapshot {
  final int studySessionsToday;
  final int daysSinceLastStudy;
  final int studyStreakDays;
  final int recentTasksCount;
  final int recentNotesCount;
  final bool hasHeavyDoorBounce;

  const SurveyContextSnapshot({
    this.studySessionsToday = 0,
    this.daysSinceLastStudy = 0,
    this.studyStreakDays = 0,
    this.recentTasksCount = 0,
    this.recentNotesCount = 0,
    this.hasHeavyDoorBounce = false,
  });
}

/// Evaluates local study/coding telemetry, selects 1 context-matched poetic prompt
/// with anti-fatigue cooldowns, and logs structured choice tags to `telemetry_survey.jsonl`.
class SurveyEngine {
  static final SurveyEngine instance = SurveyEngine._internal();
  SurveyEngine._internal();

  static const String _prefLastShownMs = 'survey_last_shown_ms';
  static const String _prefLastAnsweredMs = 'survey_last_answered_ms';
  static const String _prefShownIds = 'survey_shown_ids_v1';
  static const Duration _cooldown = Duration(hours: 8);

  static const List<PoeticPrompt> prompts = [
    // Group 1: The Stillness (1-10)
    PoeticPrompt(
      id: 1,
      group: SurveyGroup.stillness,
      question: 'Every long journey begins with an unhurried step, yet the first page is always the heaviest to turn. What is keeping your pen still tonight?',
      choices: [
        PoeticChoice('Just waiting for a quiet spark', tag: 'stillness_spark'),
        PoeticChoice('Too much noise in my head right now', tag: 'stillness_noise'),
        PoeticChoice('Nothing—I am turning the page now', tag: 'stillness_go', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 2,
      group: SurveyGroup.stillness,
      question: 'An untouched canvas holds infinite promise, though it only becomes art once the brush touches it. Shall we leave a small mark on your notes today?',
      choices: [
        PoeticChoice('Just a ten-minute sketch', tag: 'stillness_10m_note', action: SurveyActionType.openNotes),
        PoeticChoice('Still gathering my thoughts', tag: 'stillness_gathering'),
        PoeticChoice('Yes, open my workspace', tag: 'stillness_workspace', action: SurveyActionType.openNotes),
      ],
    ),
    PoeticPrompt(
      id: 3,
      group: SurveyGroup.stillness,
      question: 'The quietest rooms are the ones we haven\'t stepped into yet. Which chapter has been waiting the longest for your company?',
      choices: [
        PoeticChoice('Take me to my oldest unread notes', tag: 'stillness_unread', action: SurveyActionType.openLibrary),
        PoeticChoice('I want to start something light', tag: 'stillness_light', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('I have been reading offline', tag: 'stillness_offline'),
      ],
    ),
    PoeticPrompt(
      id: 4,
      group: SurveyGroup.stillness,
      question: 'Even a mighty river starts as a single drop choosing to move. What would make the first five minutes feel effortless right now?',
      choices: [
        PoeticChoice('A short summary to warm up', tag: 'stillness_summary', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('A quiet timer with no pressure', tag: 'stillness_timer', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Dive straight into the deep end', tag: 'stillness_deep', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 5,
      group: SurveyGroup.stillness,
      question: 'The clock moves whether we dance with it or watch from the corner. Are we stepping onto the floor tonight, or saving our strength for dawn?',
      choices: [
        PoeticChoice('Give me one short song—15 minutes', tag: 'stillness_15m', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Saving my strength for tomorrow morning', tag: 'stillness_dawn'),
        PoeticChoice('I am ready for a full session', tag: 'stillness_full', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 6,
      group: SurveyGroup.stillness,
      question: 'Seeds buried in the dark look like nothing is happening until the very day they break the soil. Have you been planting quietly away from the screen?',
      choices: [
        PoeticChoice('Yes, I studied on paper today', tag: 'stillness_paper', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Not yet, today slipped away', tag: 'stillness_slipped'),
        PoeticChoice('I am planting the first seed now', tag: 'stillness_seed', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 7,
      group: SurveyGroup.stillness,
      question: 'Sometimes silence means peace, and sometimes it means we are hiding from a mountain. How does the stillness feel to you this evening?',
      choices: [
        PoeticChoice('Like a heavy mountain—break it down for me', tag: 'stillness_mountain', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Like a needed rest before I start', tag: 'stillness_rest'),
        PoeticChoice('I am ready to climb now', tag: 'stillness_climb', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 8,
      group: SurveyGroup.stillness,
      question: 'A blank tally is never a verdict; it is just an open invitation. Would a tiny victory tonight change how tomorrow morning feels?',
      choices: [
        PoeticChoice('Yes, let us lock in one quick block', tag: 'stillness_block', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Remind me before I sleep', tag: 'stillness_remind'),
        PoeticChoice('Just browsing my files for now', tag: 'stillness_browse'),
      ],
    ),
    PoeticPrompt(
      id: 9,
      group: SurveyGroup.stillness,
      question: 'We often wait for the perfect mood to begin, forgetting that motion is what creates the warmth. Shall we strike a small match?',
      choices: [
        PoeticChoice('Light a 20-minute focus session', tag: 'stillness_match', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Let me organize my desk first', tag: 'stillness_desk'),
        PoeticChoice('I am already warm—take me to my notes', tag: 'stillness_warm', action: SurveyActionType.openNotes),
      ],
    ),
    PoeticPrompt(
      id: 10,
      group: SurveyGroup.stillness,
      question: 'The hardest part of any conversation is saying hello after a long absence. Ready to greet your coursework again?',
      choices: [
        PoeticChoice('Say hello with an easy topic', tag: 'stillness_hello_easy', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Give me five minutes to breathe first', tag: 'stillness_breathe'),
        PoeticChoice('Let us pick up right where I left off', tag: 'stillness_resume', action: SurveyActionType.openLibrary),
      ],
    ),

    // Group 2: The Architect's Distraction (11-18)
    PoeticPrompt(
      id: 11,
      group: SurveyGroup.architectsDistraction,
      question: 'We spend so much time building worlds for others to live in that we forget to tend to our own foundation. When did you last sit quietly with your pages?',
      choices: [
        PoeticChoice('Earlier today, in silence', tag: 'arch_earlier'),
        PoeticChoice('Not recently enough—switch me to study mode', tag: 'arch_switch_study', action: SurveyActionType.openLibrary),
        PoeticChoice('One last build, then I will read', tag: 'arch_one_last_build'),
      ],
    ),
    PoeticPrompt(
      id: 12,
      group: SurveyGroup.architectsDistraction,
      question: 'The craft of creation is intoxicating, yet even the greatest architect must study the laws of stone. How safe are your exam foundations feeling tonight?',
      choices: [
        PoeticChoice('A little shaky—open my lecture notes', tag: 'arch_shaky', action: SurveyActionType.openNotes),
        PoeticChoice('Balanced enough for today', tag: 'arch_balanced'),
        PoeticChoice('Lock my build tools for an hour so I read', tag: 'arch_lock', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 13,
      group: SurveyGroup.architectsDistraction,
      question: 'Your hands have been busy shaping features while your textbooks watch from the shelf. Do they deserve an hour of your brilliance before midnight?',
      choices: [
        PoeticChoice('They deserve at least thirty minutes now', tag: 'arch_30m', action: SurveyActionType.openLibrary),
        PoeticChoice('I will trade coding for reading tonight', tag: 'arch_trade', action: SurveyActionType.openLibrary),
        PoeticChoice('Tomorrow morning belongs to the books', tag: 'arch_morning'),
      ],
    ),
    PoeticPrompt(
      id: 14,
      group: SurveyGroup.architectsDistraction,
      question: 'Lines of code obey immediately, while theory asks us to slow down and listen. Have you given yourself time to simply listen and absorb this week?',
      choices: [
        PoeticChoice('Not enough—let us read a chapter', tag: 'arch_chapter', action: SurveyActionType.openLibrary),
        PoeticChoice('I learn best by building things', tag: 'arch_builder'),
        PoeticChoice('Set a reading reminder for 8 PM', tag: 'arch_8pm'),
      ],
    ),
    PoeticPrompt(
      id: 15,
      group: SurveyGroup.architectsDistraction,
      question: 'A ship with gleaming sails still needs ballast in the hull to survive the storm. Is your semester coursework heavy enough to hold you steady?',
      choices: [
        PoeticChoice('Needs more weight—show me my weak modules', tag: 'arch_weak', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Getting there, step by step', tag: 'arch_step'),
        PoeticChoice('Let me log a reading session right now', tag: 'arch_log', action: SurveyActionType.openStudyTracker),
      ],
    ),
    PoeticPrompt(
      id: 16,
      group: SurveyGroup.architectsDistraction,
      question: 'You have poured hours into the engine room lately. What happens if we lend that same fierce focus to your toughest module for twenty minutes?',
      choices: [
        PoeticChoice('Let us try that experiment right now', tag: 'arch_experiment', action: SurveyActionType.openLibrary),
        PoeticChoice('My brain only wants to code tonight', tag: 'arch_code_brain'),
        PoeticChoice('Queue that module for my next break', tag: 'arch_queue'),
      ],
    ),
    PoeticPrompt(
      id: 17,
      group: SurveyGroup.architectsDistraction,
      question: 'It is easy to love the work that applauds us immediately, and harder to love the quiet theory that tests us later. Which one has had your heart today?',
      choices: [
        PoeticChoice('The loud work—time to switch to theory', tag: 'arch_switch_theory', action: SurveyActionType.openLibrary),
        PoeticChoice('Both have had their fair share', tag: 'arch_both'),
        PoeticChoice('Take me straight to my revision list', tag: 'arch_revision', action: SurveyActionType.openQuickQuiz),
      ],
    ),
    PoeticPrompt(
      id: 18,
      group: SurveyGroup.architectsDistraction,
      question: 'Even the sharpest blade grows dull if it only cuts and never rests on the whetstone. Shall we sharpen the mind with some reading before the next sprint?',
      choices: [
        PoeticChoice('Twenty minutes on the whetstone now', tag: 'arch_whetstone', action: SurveyActionType.openLibrary),
        PoeticChoice('After I finish this current task', tag: 'arch_after_task'),
        PoeticChoice('I already revised earlier today', tag: 'arch_already_revised'),
      ],
    ),

    // Group 3: The Heavy Door (19-25)
    PoeticPrompt(
      id: 19,
      group: SurveyGroup.heavyDoor,
      question: 'Some doors feel locked only because we knock in a rush. Would a slower, gentler look at this topic make it open tonight?',
      choices: [
        PoeticChoice('Break it into tiny ten-minute pieces', tag: 'door_tiny_pieces', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Yes, let me sit with it slowly', tag: 'door_slow', action: SurveyActionType.openLibrary),
        PoeticChoice('Not tonight—give me an easier topic first', tag: 'door_easier'),
      ],
    ),
    PoeticPrompt(
      id: 20,
      group: SurveyGroup.heavyDoor,
      question: 'You have glanced through this window three times without stepping inside. Is the room too dark, or are we just missing the right key?',
      choices: [
        PoeticChoice('The notes feel too dense—simplify them', tag: 'door_simplify', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('I am missing the prerequisite basics', tag: 'door_prereq', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('I was just checking a quick formula', tag: 'door_formula'),
      ],
    ),
    PoeticPrompt(
      id: 21,
      group: SurveyGroup.heavyDoor,
      question: 'When a page pushes us away, it is usually asking to be read with a pencil rather than just our eyes. How can we make this chapter kinder to you?',
      choices: [
        PoeticChoice('Turn it into quick flashcards or questions', tag: 'door_flashcards', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Give me a 15-minute distraction-free view', tag: 'door_15m_view', action: SurveyActionType.openLibrary),
        PoeticChoice('Leave it for the weekend', tag: 'door_weekend'),
      ],
    ),
    PoeticPrompt(
      id: 22,
      group: SurveyGroup.heavyDoor,
      question: 'Even the steepest trail has flat stones where you can catch your breath. Where did this document start feeling like an uphill climb?',
      choices: [
        PoeticChoice('Right from the first definitions', tag: 'door_definitions', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Halfway through the math and logic', tag: 'door_math', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('It is fine—I am ready to read it properly now', tag: 'door_ready', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 23,
      group: SurveyGroup.heavyDoor,
      question: 'Familiarity blooms when we stop running past the things that intimidate us. Care to spend ten unhurried minutes with your hardest module?',
      choices: [
        PoeticChoice('Ten minutes, no pressure—let us go', tag: 'door_10m_hard', action: SurveyActionType.openLibrary),
        PoeticChoice('Pair it with an easy topic first', tag: 'door_pair_easy'),
        PoeticChoice('Ask me again tomorrow', tag: 'door_tomorrow'),
      ],
    ),
    PoeticPrompt(
      id: 24,
      group: SurveyGroup.heavyDoor,
      question: 'A knot only tightens when we pull it in frustration, but loosens when we study its loops. Want to untangle one small concept before moving on?',
      choices: [
        PoeticChoice('Yes, isolate just one concept for me', tag: 'door_isolate', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('I need a video or clearer example', tag: 'door_example'),
        PoeticChoice('Skip to a different module for now', tag: 'door_skip', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 25,
      group: SurveyGroup.heavyDoor,
      question: 'Your books have been gathering quiet dust for a few days while the calendar pages keep falling. Do you miss the rhythm, or are you still finding your way back?',
      choices: [
        PoeticChoice('Finding my way back right now', tag: 'door_finding_way', action: SurveyActionType.openLibrary),
        PoeticChoice('Still drifting—give me a gentle start', tag: 'door_gentle', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('I have been studying away from the app', tag: 'door_away'),
      ],
    ),

    // Group 4: The Quiet Rhythm (26-32)
    PoeticPrompt(
      id: 26,
      group: SurveyGroup.quietRhythm,
      question: 'Quiet consistency has a beauty of its own—nobody sees the late hours, yet everything grows. Are we keeping that promise to ourselves tonight?',
      choices: [
        PoeticChoice('Always—let us log today\'s block', tag: 'rhythm_log', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Just a light chapter to keep the flame alive', tag: 'rhythm_light', action: SurveyActionType.openLibrary),
        PoeticChoice('Going for a bonus session tonight', tag: 'rhythm_bonus', action: SurveyActionType.openLibrary),
      ],
    ),
    PoeticPrompt(
      id: 27,
      group: SurveyGroup.quietRhythm,
      question: 'Three days of steady footsteps leave a clear trail behind you. How does it feel to look back and see that you are no longer standing at zero?',
      choices: [
        PoeticChoice('Feels like momentum—let us keep moving', tag: 'rhythm_momentum', action: SurveyActionType.openLibrary),
        PoeticChoice('Relieved, though there is still far to go', tag: 'rhythm_relieved'),
        PoeticChoice('Ready to raise my daily target', tag: 'rhythm_raise_target', action: SurveyActionType.openStudyTracker),
      ],
    ),
    PoeticPrompt(
      id: 28,
      group: SurveyGroup.quietRhythm,
      question: 'The distance to the finish line shrinks every time you show up without being asked. Shall we shave a little more weight off tomorrow\'s workload?',
      choices: [
        PoeticChoice('Yes, let us get ahead of schedule', tag: 'rhythm_ahead', action: SurveyActionType.openLibrary),
        PoeticChoice('Sticking to my minimum quota today', tag: 'rhythm_quota'),
        PoeticChoice('Show me what is left for this week', tag: 'rhythm_week', action: SurveyActionType.openStudyTracker),
      ],
    ),
    PoeticPrompt(
      id: 29,
      group: SurveyGroup.quietRhythm,
      question: 'Late nights have their own kind of magic when the world goes silent and the pages finally make sense. How much fuel is left in the lantern tonight?',
      choices: [
        PoeticChoice('Enough for a solid 45-minute deep dive', tag: 'rhythm_45m', action: SurveyActionType.openLibrary),
        PoeticChoice('Just enough for a quick 15-minute review', tag: 'rhythm_15m', action: SurveyActionType.openQuickQuiz),
        PoeticChoice('Running low—let me wrap up soon', tag: 'rhythm_low'),
      ],
    ),
    PoeticPrompt(
      id: 30,
      group: SurveyGroup.quietRhythm,
      question: 'You have been carrying a steady rhythm lately. Would you rather protect your streak with a gentle review, or push into new territory today?',
      choices: [
        PoeticChoice('Push into a brand-new topic', tag: 'rhythm_new_topic', action: SurveyActionType.openLibrary),
        PoeticChoice('Keep it gentle with revision', tag: 'rhythm_revision', action: SurveyActionType.openNotes),
        PoeticChoice('Test me on what I read yesterday', tag: 'rhythm_test_yesterday', action: SurveyActionType.openQuickQuiz),
      ],
    ),
    PoeticPrompt(
      id: 31,
      group: SurveyGroup.quietRhythm,
      question: 'Every hour you invest now is a gift of calm to your future self on exam morning. What gift are we wrapping for yourself today?',
      choices: [
        PoeticChoice('Clearing out a tough past paper', tag: 'rhythm_past_paper', action: SurveyActionType.openLibrary),
        PoeticChoice('Summarizing a full lecture', tag: 'rhythm_summarize', action: SurveyActionType.openNotes),
        PoeticChoice('A quick 20-minute concept check', tag: 'rhythm_20m_check', action: SurveyActionType.openQuickQuiz),
      ],
    ),
    PoeticPrompt(
      id: 32,
      group: SurveyGroup.quietRhythm,
      question: 'Momentum is a fragile guest—it loves a daily invitation and leaves when ignored. Shall we set a place at the table for it right now?',
      choices: [
        PoeticChoice('Start my focus timer immediately', tag: 'rhythm_start_timer', action: SurveyActionType.openStudyTracker),
        PoeticChoice('I already studied—let me log it', tag: 'rhythm_log_done', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Give me ten minutes to settle in', tag: 'rhythm_settle'),
      ],
    ),

    // Group 5: The Front Door (33-37)
    PoeticPrompt(
      id: 33,
      group: SurveyGroup.frontDoor,
      question: 'First impressions set the mood for the whole evening. When you stepped through the front door of the app just now, did the space welcome you—or make you pause?',
      choices: [
        PoeticChoice('Felt effortless and welcoming', tag: 'ux_front_welcoming'),
        PoeticChoice('Felt a little crowded and noisy', tag: 'ux_front_crowded'),
        PoeticChoice('Took me a moment to find what I needed', tag: 'ux_front_finding'),
      ],
    ),
    PoeticPrompt(
      id: 34,
      group: SurveyGroup.frontDoor,
      question: 'A good threshold should guide your feet without making you think. When the landing screen opened today, was your next step obvious?',
      choices: [
        PoeticChoice('Crystal clear—went straight to work', tag: 'ux_next_clear'),
        PoeticChoice('Too many choices competing for attention', tag: 'ux_next_competing'),
        PoeticChoice('I wished it opened straight to my last task', tag: 'ux_next_last_task'),
      ],
    ),
    PoeticPrompt(
      id: 35,
      group: SurveyGroup.frontDoor,
      question: 'Spaces shape our thoughts before we even read a word. Does the opening screen feel like a calm study sanctuary, or a busy hallway?',
      choices: [
        PoeticChoice('Feels calm and focused', tag: 'ux_space_calm'),
        PoeticChoice('A bit like a busy hallway—simplify it', tag: 'ux_space_busy'),
        PoeticChoice('Looks good, just needs faster shortcuts', tag: 'ux_space_shortcuts'),
      ],
    ),
    PoeticPrompt(
      id: 36,
      group: SurveyGroup.frontDoor,
      question: 'If you could rearrange the furniture at the entrance of this app so your mind settles faster, what would you change first?',
      choices: [
        PoeticChoice('Hide the extra menus and keep it minimal', tag: 'ux_rearrange_minimal'),
        PoeticChoice('Put my current study module right in the center', tag: 'ux_rearrange_center_module'),
        PoeticChoice('Nothing—the layout fits my eyes well', tag: 'ux_rearrange_good'),
      ],
    ),
    PoeticPrompt(
      id: 37,
      group: SurveyGroup.frontDoor,
      question: 'Patience is a virtue, though waiting at the doorway tests it. Did the app wake up fast enough to catch your train of thought today?',
      choices: [
        PoeticChoice('Instant as thought', tag: 'ux_speed_instant'),
        PoeticChoice('There was a slight hesitation at startup', tag: 'ux_speed_hesitation'),
        PoeticChoice('Felt noticeably heavy loading the first screen', tag: 'ux_speed_heavy'),
      ],
    ),

    // Group 6: The Ink & Page (38-41)
    PoeticPrompt(
      id: 38,
      group: SurveyGroup.inkAndPage,
      question: 'The finest tools disappear in your hand while you think. When you were taking notes earlier, did the editor keep up with your mind—or get in your way?',
      choices: [
        PoeticChoice('Disappeared completely—smooth flow', tag: 'ux_editor_smooth'),
        PoeticChoice('Stumbled once or twice while formatting', tag: 'ux_editor_format'),
        PoeticChoice('Felt heavier and slower than pen and paper', tag: 'ux_editor_slow'),
      ],
    ),
    PoeticPrompt(
      id: 39,
      group: SurveyGroup.inkAndPage,
      question: 'Writing is how we whisper to our future selves. When you look back at the notes you have captured here, do they feel easy to revisit and read?',
      choices: [
        PoeticChoice('Clean and a pleasure to read', tag: 'ux_notes_clean'),
        PoeticChoice('A bit messy—formatting needs better defaults', tag: 'ux_notes_messy'),
        PoeticChoice('Hard to search and connect related ideas', tag: 'ux_notes_search'),
      ],
    ),
    PoeticPrompt(
      id: 40,
      group: SurveyGroup.inkAndPage,
      question: 'Every writer has a small friction that breaks their spell. What almost interrupted your train of thought the last time you typed in your workspace?',
      choices: [
        PoeticChoice('Switching between my PDF and my notes', tag: 'ux_notes_pdf_switch'),
        PoeticChoice('Formatting shortcuts didn\'t behave as expected', tag: 'ux_notes_shortcuts'),
        PoeticChoice('Nothing—the writing flow stayed unbroken', tag: 'ux_notes_unbroken'),
      ],
    ),
    PoeticPrompt(
      id: 41,
      group: SurveyGroup.inkAndPage,
      question: 'If your note page could do one quiet favor for you while you study, what would lighten your load the most?',
      choices: [
        PoeticChoice('Auto-highlight key definitions and formulas', tag: 'ux_notes_highlight'),
        PoeticChoice('Let me link notes directly to past exam questions', tag: 'ux_notes_link_exams'),
        PoeticChoice('Keep it pure and simple—don\'t add clutter', tag: 'ux_notes_keep_pure'),
      ],
    ),

    // Group 7: The Quiet Rooms (42-50)
    PoeticPrompt(
      id: 42,
      group: SurveyGroup.quietRooms,
      question: 'Every house has a quiet room that nobody visits. Are there features in here you haven\'t touched because they are hidden, or because you don\'t need them?',
      choices: [
        PoeticChoice('I forgot half of them were even there', tag: 'ux_rooms_forgot'),
        PoeticChoice('They don\'t quite fit how I actually study', tag: 'ux_rooms_mismatch'),
        PoeticChoice('I use everything I need—the rest is noise', tag: 'ux_rooms_lean'),
      ],
    ),
    PoeticPrompt(
      id: 43,
      group: SurveyGroup.quietRooms,
      question: 'Good architecture feels solid underfoot without drawing attention to itself. As you moved between services this week, did the transitions feel seamless?',
      choices: [
        PoeticChoice('Seamless—everything felt connected', tag: 'ux_arch_seamless'),
        PoeticChoice('Some services feel bolted on and separate', tag: 'ux_arch_bolted'),
        PoeticChoice('I hit a few rough edges and glitches', tag: 'ux_arch_glitches'),
      ],
    ),
    PoeticPrompt(
      id: 44,
      group: SurveyGroup.quietRooms,
      question: 'When a craftsman prepares to upgrade a home, they ask those who live inside where the draft comes from. Which corner of the app feels the coldest right now?',
      choices: [
        PoeticChoice('The landing and navigation flow', tag: 'ux_cold_landing'),
        PoeticChoice('The study tracker and file organization', tag: 'ux_cold_study_files'),
        PoeticChoice('Background speed and responsiveness', tag: 'ux_cold_speed'),
      ],
    ),
    PoeticPrompt(
      id: 45,
      group: SurveyGroup.quietRooms,
      question: 'Sometimes we build clever machinery when all the soul really wanted was a quiet bench. Which part of the app feels over-engineered to you lately?',
      choices: [
        PoeticChoice('The dashboard has too many moving parts', tag: 'ux_over_dashboard'),
        PoeticChoice('Setting up a study session takes too many taps', tag: 'ux_over_session_taps'),
        PoeticChoice('Everything feels lean and purposeful', tag: 'ux_over_lean'),
      ],
    ),
    PoeticPrompt(
      id: 46,
      group: SurveyGroup.quietRooms,
      question: 'Trust is built when nothing gets lost in the dark. Do you feel completely confident that your notes, logs, and progress are safe under the hood?',
      choices: [
        PoeticChoice('Completely confident', tag: 'ux_trust_full'),
        PoeticChoice('I wish I saw a clearer offline sync indicator', tag: 'ux_trust_sync_indicator'),
        PoeticChoice('A backup or export button would give me peace', tag: 'ux_trust_backup'),
      ],
    ),
    PoeticPrompt(
      id: 47,
      group: SurveyGroup.quietRooms,
      question: 'Even these quiet questions at the doorway are part of the architecture. Do our brief check-ins feel like a thoughtful companion, or an interruption?',
      choices: [
        PoeticChoice('Like a thoughtful nudge that keeps me honest', tag: 'ux_survey_thoughtful'),
        PoeticChoice('Keep them, just make them appear less often', tag: 'ux_survey_less_often'),
        PoeticChoice('Make them shorter when I am in a rush', tag: 'ux_survey_shorter'),
      ],
    ),
    PoeticPrompt(
      id: 48,
      group: SurveyGroup.quietRooms,
      question: 'When a single feature earns your affection, you return to it without thinking. Which room in this app has quietly become your favorite place to work?',
      choices: [
        PoeticChoice('The note-taking and reading workspace', tag: 'ux_fav_notes_reading'),
        PoeticChoice('The momentum and streak whispers', tag: 'ux_fav_whispers'),
        PoeticChoice('Still waiting for a feature to truly win me over', tag: 'ux_fav_waiting'),
      ],
    ),
    PoeticPrompt(
      id: 49,
      group: SurveyGroup.quietRooms,
      question: 'Every season calls for a little renovation. Before the next update is forged, where should we pour our energy so your semester becomes easier?',
      choices: [
        PoeticChoice('Polish the speed and stability of what exists', tag: 'ux_prio_speed'),
        PoeticChoice('Deepen the study and revision tools', tag: 'ux_prio_study'),
        PoeticChoice('Redesign the landing screen and navigation', tag: 'ux_prio_landing'),
      ],
    ),
    PoeticPrompt(
      id: 50,
      group: SurveyGroup.quietRooms,
      question: 'We began at zero with a promise to pass this semester and refine the craft along the way. Looking at your work and this tool together, what does tonight ask of you?',
      choices: [
        PoeticChoice('Close the editor and read my coursework now', tag: 'closing_read_now', action: SurveyActionType.openLibrary),
        PoeticChoice('Log one solid study block before midnight', tag: 'closing_log_block', action: SurveyActionType.openStudyTracker),
        PoeticChoice('Fix one tiny bug, then straight to the books', tag: 'closing_bug_then_books'),
      ],
    ),
  ];

  /// Pure trigger-group rule evaluator (also directly unit-testable).
  @visibleForTesting
  static SurveyGroup selectGroupForContext(SurveyContextSnapshot snap) {
    if (snap.hasHeavyDoorBounce) {
      return SurveyGroup.heavyDoor;
    }
    if (snap.studyStreakDays >= 3 && snap.studySessionsToday > 0) {
      return SurveyGroup.quietRhythm;
    }
    if (snap.studySessionsToday == 0 && snap.recentTasksCount >= 3) {
      return SurveyGroup.architectsDistraction;
    }
    if (snap.studySessionsToday == 0 || snap.daysSinceLastStudy >= 2) {
      return SurveyGroup.stillness;
    }
    if (snap.recentNotesCount >= 2) {
      return SurveyGroup.inkAndPage;
    }
    return SurveyGroup.frontDoor;
  }

  /// Selects the most relevant prompt for current workspace telemetry, obeying cooldowns.
  /// Returns `null` when inside cooldown unless [ignoreCooldown] is true.
  Future<PoeticPrompt?> pickPrompt({bool ignoreCooldown = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();

      if (!ignoreCooldown) {
        final lastAnsweredMs = prefs.getInt(_prefLastAnsweredMs) ?? 0;
        if (lastAnsweredMs > 0 &&
            now.difference(DateTime.fromMillisecondsSinceEpoch(lastAnsweredMs)) <
                _cooldown) {
          return null;
        }
      }

      final snap = await _gatherTelemetrySnapshot();
      final targetGroup = selectGroupForContext(snap);

      // Mix 70% contextual trigger + 30% UX/product feedback room
      final useUxGroup = Random().nextInt(10) >= 7;
      final candidateGroups = useUxGroup
          ? [SurveyGroup.frontDoor, SurveyGroup.inkAndPage, SurveyGroup.quietRooms]
          : [targetGroup];

      final shownIdsRaw = prefs.getStringList(_prefShownIds) ?? const [];
      final shownIds = shownIdsRaw.map((e) => int.tryParse(e) ?? -1).toSet();

      var candidates = prompts
          .where((p) =>
              candidateGroups.contains(p.group) && !shownIds.contains(p.id))
          .toList();

      if (candidates.isEmpty) {
        candidates = prompts
            .where((p) => candidateGroups.contains(p.group))
            .toList();
      }
      if (candidates.isEmpty) candidates = prompts;

      final selected = candidates[now.hour % candidates.length];
      await prefs.setInt(_prefLastShownMs, now.millisecondsSinceEpoch);
      return selected;
    } catch (_) {
      return prompts.first;
    }
  }

  Future<SurveyContextSnapshot> _gatherTelemetrySnapshot() async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);

    final studyLogs = await DatabaseHelper.instance.getAllStudyLogs();
    final analytics = await DatabaseHelper.instance.getStudyAnalytics();
    final tasks = await DatabaseHelper.instance.getAllTasks();
    final notes = await DatabaseHelper.instance.getAllNotes();

    int todaySessions = 0;
    int daysSinceLast = 999;
    final Map<String, int> docOpenCounts = {};

    for (final s in studyLogs) {
      if (s.timestamp.isAfter(todayStart)) {
        todaySessions++;
      }
      final diffDays = now.difference(s.timestamp).inDays;
      if (diffDays < daysSinceLast) {
        daysSinceLast = diffDays;
      }
      if (now.difference(s.timestamp).inDays <= 7 && s.documentId.isNotEmpty) {
        docOpenCounts[s.documentId] = (docOpenCounts[s.documentId] ?? 0) + 1;
      }
    }

    final streak = analytics['streakDays'] as int? ?? 0;
    final hasBounce = docOpenCounts.values.any((count) => count >= 3);

    final recentTasks = tasks
        .where((t) => now.difference(t.updatedAt).inHours <= 24)
        .length;
    final recentNotes = notes
        .where((n) => now.difference(n.updatedAt).inHours <= 24)
        .length;

    return SurveyContextSnapshot(
      studySessionsToday: todaySessions,
      daysSinceLastStudy: daysSinceLast,
      studyStreakDays: streak,
      recentTasksCount: recentTasks,
      recentNotesCount: recentNotes,
      hasHeavyDoorBounce: hasBounce,
    );
  }

  /// Logs the tapped survey response cleanly to `~/Zwanane/telemetry_survey.jsonl`
  /// and marks cooldown so it doesn't repeat immediately.
  Future<void> recordResponse({
    required PoeticPrompt prompt,
    required int choiceIndex,
  }) async {
    final choice = prompt.choices[choiceIndex];
    final now = DateTime.now();

    try {
      final file = await AppStorage.instance.telemetrySurveyFile;
      final line = jsonEncode({
        'prompt_id': prompt.id,
        'group': prompt.group.name,
        'choice_index': choiceIndex,
        'choice_text': choice.label,
        'survey_tag': choice.tag,
        'timestamp': now.toUtc().toIso8601String(),
      });
      await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint('SurveyEngine recordResponse write error: $e');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefLastAnsweredMs, now.millisecondsSinceEpoch);
      final shown = prefs.getStringList(_prefShownIds)?.toList() ?? [];
      shown.add(prompt.id.toString());
      if (shown.length > prompts.length) {
        shown.removeRange(0, shown.length - prompts.length);
      }
      await prefs.setStringList(_prefShownIds, shown);
    } catch (_) {}
  }
}
