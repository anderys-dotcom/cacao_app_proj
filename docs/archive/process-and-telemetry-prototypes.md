# Process entry and telemetry prototypes

## Purpose
Show proposed processing and monitoring layouts for evaluation.

## Flow
1. A developer opens the standalone process or monitoring screen.
2. The process form accepts local input and displays feedback.
3. Monitoring displays example batch and environmental readings.

## Inputs and outputs
Inputs are process form fields and a sensor-sync button. Outputs are local screen feedback and sample telemetry cards.

## Rules and edge cases
These screens are outside the registered routes in `main.dart`. The displayed sensor readings and sync feedback are sample behavior. No operational record is established by these screens.

## Related code
The prototype screens were removed during the unused-code cleanup. The operational workflows are implemented in the inventory feature. `lib/main.dart` remains the app entry point.
