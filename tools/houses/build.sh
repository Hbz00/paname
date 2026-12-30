#!/bin/zsh
# build.sh [plan] : makes the check of the town's house fronts into .out/houses/check and runs it with a plan file
cd ${0:A:h}/../..; o=.out/houses; mkdir -p $o
rm -f $o/check.new; lockf -k -t 1200 .out/build.lock swiftc -O -swift-version 5 Sources/{Math,Flat,PlanFile,PlotHouse,FrontPlan,TownLay,TownGraph}.swift tools/laycheck/rim.swift tools/houses/main.swift -o $o/check.new 2>&1 | grep "error:" ; mv $o/check.new $o/check || exit 1; [[ -n $1 ]] && $o/check $1
