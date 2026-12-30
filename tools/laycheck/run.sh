#!/bin/zsh
# checks the ground of a plan without a picture: tools/laycheck/run.sh <plan>
cd "${0:A:h}/../.."; swiftc -O -swift-version 5 -o .out/laycheck Sources/{Math,Flat,PlanFile,TownGraph,TownLay}.swift tools/laycheck/{rim,main}.swift 2>&1 | grep error | head -20; .out/laycheck "$@"
