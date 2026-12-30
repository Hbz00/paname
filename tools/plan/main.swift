import Foundation
// Runs the plan code without the game: zsh tools/plan.sh [test ...]
setvbuf(stdout, nil, _IOLBF, 0); PlanTest.run(Array(CommandLine.arguments.dropFirst()))
