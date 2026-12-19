# Guide: finish FossilAI and merge it into main

Detailed steps for finishing the FossilAI work and merging it into `main`, written for the student and the AI assistant helping her. "I" and "me" below mean the student. The app must be uploaded to a competition by **December 23**, so everything must be working, tested and merged before then.

**For the AI assistant:** work in small steps and show what you changed after each one. Ask the student before anything that can't be undone, such as pushing to `main`, deleting files or changing Firestore.

## Where things stand

- `main` has the newest app work: "Big Changes to Algorithm" (better fossil identification with evidence and candidate checks, IUCN lookups, taxon review) and "Changed Names" (the app is now called **Deep Time**).
- `feat/FossilAI` has the FossilAI work, built before those two commits:
  - The camera screen asks whether you are photographing a **fossil, rock, shark tooth or footprint**, and only that section's identifier runs (`SectionedIdentifyRepository`). All four use Gemini with separate prompts for now.
  - **Footprints:** the app traces an outline automatically and the user edits it (drag a dot, tap to add one, double tap to remove one) before it is identified.
  - If a photo doesn't fit the chosen section, the app says so and offers another section, which runs only if the user taps it.
  - `fossilai/` is the Python dataset and training stack. 200 photos are reviewed. Fossil has 191 of the 200 needed; rock, shark tooth and footprint have almost none. No FossilAI model is trained yet.
- Read `docs/fossilai-v2-sections-plan.md` first. It explains the design and the decisions already made.

## Rules

- Never commit API keys (`fossilai/.env`, any `GEMINI_API_KEY`), image files from `fossilai/data/`, `dino_app/android/build/`, `firebase-debug.log` or `.DS_Store` files. `main` already tracks `firebase-debug.log` and `outputs/.DS_Store`: propose removing them from git and adding them to `.gitignore`.
- Don't edit `dino_app/assets/data/taxa.json`, `seed/` or Firestore without asking me. Follow `docs/taxon-database-update-guidelines.md` when we do.
- Do the merge on a new branch, not on `main`.

## Step 1: merge

1. Fetch, then create `merge/fossilai-into-main` from the latest `origin/main`.
2. Merge `origin/feat/FossilAI` into it. Expect conflicts in these 8 files:
   - `dino_app/lib/data/repositories/gemini_identify_repository.dart`
   - `dino_app/lib/data/repositories/identify_repository.dart`
   - `dino_app/lib/data/services/gemini_vision_service.dart`
   - `dino_app/lib/data/strata_services.dart`
   - `dino_app/lib/models/captured_specimen.dart`
   - `dino_app/lib/models/id_result.dart`
   - `dino_app/lib/screens/id_result/id_result_screen.dart`
   - `dino_app/lib/screens/identify/identify_screen.dart`
3. How to resolve them:
   - **Keep main's fossil identification whole.** Main's `GeminiIdentifyRepository` becomes the fossil identifier inside `SectionedIdentifyRepository`. Don't bring back the older fossil logic from the branch.
   - From the branch, keep only what the sections need: the `section` / `outline` parameters on `identify()`, `generateJson()` in `GeminiVisionService` (used by `SectionVision`), and `buildGenusResult()` with `section` and `knownTaxa` (used by the shark tooth identifier). Rewrite them to fit main's code where needed.
   - `IdResult` and `CapturedSpecimen`: keep all of main's new fields and add the branch's `section`, `title`, `suggestedSection` and `outline`.
   - `identify_screen.dart` and `id_result_screen.dart`: keep main's layout and evidence display, and add the section picker, the "Change section" row and the no-genus result body.
   - Use the name **Deep Time** in any new user-facing text. Code names such as `StrataColors` stay as they are.
4. Explain each conflict to me before you resolve it.

## Step 2: test

1. In `dino_app/`, run `dart analyze lib test` and `flutter test`. Fix anything the merge broke. Before the merge, one test failed on `feat/FossilAI`: `account_flow_test.dart` "Onboarding sign-up creates a standard users profile". Check whether it still fails, and fix it if that's quick.
2. In `fossilai/`, run `.\.venv\Scripts\python -m pytest`. 43 tests should pass.
3. Help me test on a real phone, with `flutter run --dart-define=GEMINI_API_KEY=...`:
   - each of the four sections with a real photo;
   - a wrong section (for example, a rock photo under Shark tooth), then tapping the suggested section;
   - a footprint: check the outline, edit it, then identify;
   - the app with no key (demo mode).

## Step 3: get it ready for the competition

Do these in order, and stop to check with me after each one:

1. **Gemini limit.** The project's key is on Gemini's free tier, which allowed only 20 requests a day when we tested. A footprint uses two requests (trace, then identify). Judges could hit the limit during a demo. Help me check the current limit in Google AI Studio and decide whether to enable billing. Don't put the key in the repository.
2. **Friendly errors.** When Gemini fails (limit reached, no internet), the result screen shows the raw error, including a long quota message. Replace it with a short, friendly message and a Retry button. Keep the details in the debug log.
3. **Footprint traces.** Automatic outlines can be rough. Make sure the editing hint is clear, and that "Reset" and the starter shape work on a phone.
4. **Shark tooth results.** The catalog has *Otodus*, *Carcharodon* and *Isurus*, but not *Hemipristis*, *Carcharhinus*, *Carcharias* or *Galeocerdo*, so those results have fewer facts. Ask me before adding taxa.
5. Anything else that makes the demo smoother. List ideas and let me choose.

## Step 4: finish

1. Push `merge/fossilai-into-main` and open a pull request into `main`. Use a clear summary and the test results.
2. I'll review it and merge it myself.
3. After merging, make a release build for the competition and check it on a phone.

## Not before December 23

Training FossilAI models, collecting more photos, and the permission emails to UF and the DinoTracker authors can all wait until after the competition.
