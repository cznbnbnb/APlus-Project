import Foundation

func testPhaseOperations() throws {
    let day = try Day("2026-12-07")
    let calendar = WorkCalendar(preset:"none",holidays:[day+2],workdays:[day+5])
    let plan = Plan(version:4,name:"阶段操作",start:day,calendar:calendar,nextId:21,tasks:[
        Task(id:15,title:"计划负责人",phase:"外层 / 联调",owner:"项目组",duration:30,start:day+21,note:"原说明"),
        Task(id:3,title:"软硬件",phase:"外层 / 联调",duration:10,parentId:15),
        Task(id:4,title:"装配",phase:"外层 / 联调",duration:2,parentId:3),
        Task(id:5,title:"联机",phase:"外层 / 联调",links:try Link.parse("4FS"),parentId:3),
        Task(id:6,title:"里程碑",phase:"外层 / 联调",duration:0,links:try Link.parse("5FS"),parentId:15),
        Task(id:7,title:"待排",phase:"外层 / 联调",parentId:15,unscheduled:true),
        Task(id:8,title:"等待前置",phase:"外层／联调／检查",links:try Link.parse("7FS")),
        Task(id:9,title:"另一组",phase:"外层 / 复核"),
        Task(id:10,title:"同名另段",phase:"外层 / 联调"),
        Task(id:20,title:"后续",phase:"交付",links:try Link.parse("6FS"))
    ])
    let before = try Schedule(plan), named = try before.phase(first:15,depth:1)
    check(named.name == "联调" && named.range == 0..<7 && named.span == Span(start:day,end:day+4))
    check(try before.phase(first:15,depth:nil).range == 1..<6)
    check(try before.phase(first:10,depth:1).range == 8..<9)
    check(try before.phase(first:8,depth:2).span == nil)
    check(before.childPhases[15]?.count == 4 && before.childPhases[15]?.span == named.span)
    check(before.end == before.dates[20]!.end && before.forecastEnd == before.end)
    var dates = Plan(version:4,name:"仅统计末级任务",start:day,calendar:calendar,nextId:4,tasks:[
        Task(id:1,title:"外层",duration:30,start:day-20,progress:100,actual:day+39,due:day+42),
        Task(id:2,title:"内层",duration:20,parentId:1,due:day-10),
        Task(id:3,title:"待协调",start:day+3,parentId:2,unscheduled:true)
    ])
    let waiting = try Schedule(dates)
    check(waiting.allPending && waiting.workCount == 0 && waiting.firstDue == nil && waiting.lastDue == nil)
    check(waiting.childPhases[1]?.count == 1 && waiting.childPhases[1]?.span == nil && waiting.childPhases[2]?.duration == nil)
    dates.tasks[2].unscheduled = nil
    let actual = try Schedule(dates)
    check(!actual.allPending && actual.projectStart == day+3 && actual.end == day+3 && actual.workCount == 1)
    check(actual.forecastEnd == day+3 && actual.slack[3]==0 && actual.childPhases[1]?.duration == 1)
    check(actual.childPhases[1]?.progress == 0 && actual.outline.completedBranches.isEmpty)
    dates.tasks[2].progress = 100
    check(try Schedule(dates).outline.completedBranches.count == 3)
    rejects { _ = try before.phase(first:3,depth:1) }
    rejects { _ = try before.phase(first:15,depth:Int.max) }
    rejects { _ = try before.phase(first:15,depth:-1) }
    rejects { _ = try before.phase(first:99,depth:nil) }
    rejects { _ = try before.phase(first:4,depth:nil) }
    rejects { _ = try plan.movingPhase(first:8,depth:2,to:day+1,schedule:before) }
    check(try plan.movingPhase(first:15,depth:1,to:day,schedule:before) == plan)
    let moved = try plan.movingPhase(first:15,depth:1,to:day+4,schedule:before)
    let after = try Schedule(moved)
    check(try plan.movingPhase(first:15,depth:nil,to:day+4,schedule:before) == moved)
    check(after.dates[4] == Span(start:day+4,end:day+5))
    check(after.dates[5]?.start == day+7 && after.dates[6]?.start == day+8 && after.dates[20]?.start == day+9)
    check(after.pending == [7,8] && after.dates[9] == before.dates[9] && after.dates[10] == before.dates[10])
    var expected = plan
    expected.tasks[2].start = day+4
    check(moved == expected,"只有起点需要指定日期，母任务、自动衔接、里程碑和待排内容均保留")
    let reopened = try readPlan(moved.fileData())
    check(reopened == moved)
    check(try Schedule(reopened).phase(first:15,depth:nil).span == Span(start:day+4,end:day+8))

    let namedOut = try moved.dissolvingPhase(first:15,depth:1,schedule:after)
    check(namedOut.tasks.map(\.phase) == Array(repeating:"外层",count:6) + ["外层 / 检查","外层 / 复核","外层 / 联调","交付"])
    check(namedOut.tasks.map(\.parentId) == moved.tasks.map(\.parentId))
    let parentOut = try moved.dissolvingPhase(first:15,depth:nil,schedule:after)
    check(parentOut.tasks.map(\.parentId) == [nil,nil,3,3,nil,nil,nil,nil,nil,nil])
    check(parentOut.tasks[0] == plan.tasks[0] && parentOut.tasks.map(\.links) == plan.tasks.map(\.links))
    check(try Schedule(parentOut).childPhases[15] == nil)
    let innerOut = try moved.dissolvingPhase(first:3,depth:nil,schedule:after)
    check(innerOut.tasks.map(\.parentId) == [nil,15,15,15,15,15,nil,nil,nil,nil])
    check(innerOut.tasks[1] == plan.tasks[1])

    for (left,right,first,depth) in [
        ("试产 / 检查","检查",1,0),
        ("检查 / 项目一","试产 / 检查",2,0),
        ("甲／检查","甲 / 试产 / 检查 / 硬件",2,1),
        ("甲 / 试产 / 检查","甲 / 检查 / 硬件",1,1)
    ] {
        let adjacent = Plan(name:"同名边界",start:day,nextId:3,tasks:[
            Task(id:1,title:"前段",phase:left),Task(id:2,title:"后段",phase:right)
        ])
        do {
            _ = try adjacent.dissolvingPhase(first:first,depth:depth,schedule:Schedule(adjacent))
            check(false,"解散不能合并相邻的同名阶段")
        } catch let issue as Issue {
            check(issue.message.contains("检查") && issue.message.contains("改名"))
        }
    }
    let separate = Plan(name:"不同上级",start:day,nextId:3,tasks:[
        Task(id:1,title:"前段",phase:"甲 / 检查"),Task(id:2,title:"后段",phase:"乙 / 试产 / 检查")
    ])
    let promoted = try separate.dissolvingPhase(first:2,depth:1,schedule:Schedule(separate))
    check(promoted.tasks.map(\.phase) == ["甲 / 检查","乙 / 检查"])
    check(try Schedule(promoted).phase(first:2,depth:1).range == 1..<2)

    let limited = Plan(name:"外部约束",start:day,calendar:calendar,nextId:4,tasks:[
        Task(id:1,title:"备料",duration:2),Task(id:2,title:"准备",phase:"生产"),
        Task(id:3,title:"制造",phase:"生产",links:try Link.parse("1FS"))
    ])
    let original = try Schedule(limited)
    rejects { _ = try limited.movingPhase(first:2,depth:0,to:day-3,schedule:original) }
    let later = try limited.movingPhase(first:2,depth:0,to:day+6,schedule:original)
    check(later.tasks[1].start == day+7 && later.tasks[2].start == day+9)
    check(later.tasks[2].links == limited.tasks[2].links)

    let flexible = Plan(name:"向前平移",start:day,calendar:calendar,nextId:4,tasks:[
        Task(id:1,title:"甲",phase:"准备"),Task(id:2,title:"乙",phase:"准备",links:try Link.parse("1SS+1")),
        Task(id:3,title:"非本阶段旧任务",start:day-14)
    ])
    let earlier = try flexible.movingPhase(first:1,depth:0,to:day-7,schedule:Schedule(flexible))
    check(earlier.version == 4 && earlier.tasks[1].start == nil && earlier.tasks[2].legacyStart == day-14)
    check(try Schedule(earlier).dates[2]?.start == day-6)
    check(try Schedule(earlier).dates[3]?.start == day)

    let special = Plan(version:4,name:"不同日历",start:day,calendar:WorkCalendar(preset:"none"),nextId:4,tasks:[
        Task(id:1,title:"排班",phase:"项目",start:day+4),
        Task(id:2,title:"周六补班",phase:"项目",start:day+7,extraDays:[day+5]),
        Task(id:3,title:"连续计时",phase:"项目",duration:3,start:day+6,continuous:true)
    ])
    let translated = try special.movingPhase(first:1,depth:0,to:day+7,schedule:Schedule(special))
    check(translated.tasks.map(\.start) == [day+7,day+9,day+9])
    check(try translated.movingPhase(first:1,depth:0,to:day+4,schedule:Schedule(translated)) == special)

    let fixed = Plan(version:4,name:"原表日期",start:day,calendar:calendar,nextId:4,tasks:[
        Task(id:1,title:"装配",phase:"试制"),
        Task(id:2,title:"转运",links:try Link.parse("1FS")),
        Task(id:3,title:"检验",links:try Link.parse("2FS"),fixed:Span(start:day+3,end:day+3))
    ])
    rejects { _ = try fixed.movingPhase(first:1,depth:0,to:day+1,schedule:Schedule(fixed)) }
    check(try fixed.movingPhase(first:1,depth:0,to:day-1,schedule:Schedule(fixed)) == fixed)

    let imported = Plan(version:4,name:"阶段内固定日期",start:day,calendar:calendar,nextId:5,tasks:[
        Task(id:1,title:"备料",duration:2),
        Task(id:2,title:"生产",phase:"试制",duration:2,links:try Link.parse("1FS"),
             fixed:Span(start:day+3,end:day+4),source:SourceTask(start:(day+3).description,end:(day+4).description)),
        Task(id:3,title:"下线",phase:"试制",duration:0,start:day+5,links:try Link.parse("2FS"),
             fixed:Span(start:day+5,end:day+5)),
        Task(id:4,title:"试运转",phase:"试制",duration:3,start:day+4,continuous:true,
             fixed:Span(start:day+4,end:day+6))
    ])
    let pins = try Schedule(imported)
    rejects { _ = try imported.movingPhase(first:2,depth:0,to:day+1,schedule:pins) }
    let pinned = try imported.movingPhase(first:2,depth:0,to:day+5,schedule:pins)
    check(pinned.tasks[1].fixed == Span(start:day+5,end:day+7) && pinned.tasks[1].start == nil)
    check(pinned.tasks[2].fixed == Span(start:day+8,end:day+8) && pinned.tasks[2].start == day+8)
    check(pinned.tasks[3].fixed == Span(start:day+6,end:day+8))
    check(pinned.tasks[1].source == imported.tasks[1].source && pinned.tasks.map(\.links) == imported.tasks.map(\.links))
    check(try readPlan(pinned.fileData()) == pinned)
    var mismatch = imported
    mismatch.tasks[1].fixed?.end = day+5
    do {
        _ = try mismatch.movingPhase(first:2,depth:0,to:day+5,schedule:Schedule(mismatch))
        check(false,"不能静默改写与工期不符的原表区间")
    } catch let issue as Issue {
        check(issue.message.contains("#2") && issue.message.contains("工期") && issue.message.contains("先调整"))
    }

    var chain = Plan(version:4,name:"两万项按前置连续排期",start:day,calendar:WorkCalendar(preset:"none"),nextId:20001)
    for id in 1...20000 {
        let links = id == 1 ? []:[Link(id:id-1,type:.FS,lag:0)]
        chain.tasks.append(Task(id:id,title:"第 \(id) 项",phase:"连续生产",links:links))
    }
    let long = try Schedule(chain)
    let shifted = try chain.movingPhase(first:1,depth:0,to:day+1,schedule:long)
    check(shifted.tasks.filter { $0.start != nil }.map(\.id) == [1])
    check(try Schedule(shifted).dates[20000]?.end == chain.calendar.shift(long.end,by:1))
    try testPhaseEvents(day)
    try testPhaseDates(day)
    try testPhaseRecords(day)
    print("阶段操作 · 连续同名段、嵌套母任务、工作日间隔、外部前置、待排及重开通过")
}

private func testPhaseRecords(_ day:Day) throws {
    let p = Plan(version:4,name:"阶段资料",start:day,calendar:WorkCalendar(preset:"none"),nextId:5,tasks:[
        Task(id:1,title:"装配",owner:"原负责人",duration:0,progress:100,note:"原记录"),
        Task(id:2,title:"结构",duration:2,progress:40,parentId:1),
        Task(id:3,title:"电气",duration:4,progress:60,parentId:1),
        Task(id:4,title:"验收",links:try Link.parse("1FS"))
    ])
    let s = try Schedule(p)
    check(!s.isScheduledMilestone(p.tasks[0]))
    check(try !s.weekText(owner:"原负责人",on:day,calendar:p.calendar).contains("装配"))
    check(try p.restoreOptions(CellKey(id:1,column:.duration),from:p).isEmpty)
    rejects { _ = try p.restoring(CellKey(id:1,column:.progress),from:p) }
    var changed = p
    changed.tasks[2].duration = 5
    check(try changed.restoreOptions(CellKey(id:4,column:.start),from:p) == [CellKey(id:3,column:.duration)])
    let empty = Plan(name:"阶段资料",start:day)
    for event in [try ReplayTransition(empty,p),try ReplayTransition(p,empty)] {
        let item = event.items.first { $0.id == 1 }!
        check(!item.milestone && item.fields.map(\.name) == ["阶段","工期","进度"])
        check(item.fields.map(\.comparison).joined().contains("50%"))
    }
    let synced = FeishuOutline(p,s).tasks
    check(synced[1][3] == "4" && synced[1][7] == "50%" && synced[1][8] == "进行中" && synced[1][17] == "阶段")
    check(synced[1][15] == "1" && synced[1][2] == "原负责人" && synced[1][10] == "原记录")
    var old = [FeishuTable.headers] + (try FeishuTable(p.scheduleBeforePhaseRollup(),legacyOutline:s.outline).rows)
    check(old[1][3] == "0" && old[1][7] == "100%" && old[4][4] != synced[4][4])
    let binding = FeishuBinding(book:"示例",sheetID:"表",name:"阶段资料",count:4,
                                digest:try FeishuTable.fingerprint(old),synced:Date(),viewID:"层级")
    old[2][7] = "55%"
    let feedback = try FeishuFeedback(old,binding:binding,base:p,current:p)
    check(feedback.plan.tasks[1].progress == 55 && feedback.plan.tasks[0] == p.tasks[0])
    old[1][7] = "20%"
    rejects { _ = try FeishuFeedback(old,binding:binding,base:p,current:p) }
    var different = p
    different.tasks[0].owner = "原版本不符"
    rejects { _ = try FeishuFeedback(synced,binding:binding,base:different,current:p) }
}

private func testPhaseDates(_ day:Day) throws {
    let calendar = WorkCalendar(preset:"none")
    var p = Plan(version:4,name:"阶段起止和四种依赖",start:day,calendar:calendar,nextId:10,tasks:[
        Task(id:1,title:"制作",duration:30,start:day-70),
        Task(id:2,title:"准备",duration:10,parentId:1),
        Task(id:3,title:"较早开工",start:day+1,links:try Link.parse("1FS"),parentId:2),
        Task(id:4,title:"最后完工",duration:2,start:day+2,parentId:1),
        Task(id:9,title:"未安排",parentId:1,unscheduled:true),
        Task(id:5,title:"出货",duration:2,links:try Link.parse("1FS")),
        Task(id:6,title:"现场",links:try Link.parse("1SS")),
        Task(id:7,title:"清场",links:try Link.parse("1FF")),
        Task(id:8,title:"进场",links:try Link.parse("1SF"))
    ])
    let s = try Schedule(p)
    check(s.phaseConflict.isEmpty && s.projectStart == day+1 && s.end == day+7)
    check(s.dates[1] == Span(start:day+1,end:day+3) && s.dates[2] == s.dates[3])
    check(s.slack[3] == 2 && s.slack[4] == 0 && s.driving[5] == [1])
    check(s.dates[5]?.start == day+4 && s.dates[6]?.start == day+1)
    check(s.dates[7]?.end == day+3 && s.dates[8]?.end == day+1)
    check(s.compressionCandidates().map(\.id) == [4,5])
    let limits = try s.latest(s.end,milestone:5,calendar:calendar)
    check(limits.map(\.task.id) == [3,4,5] && limits[0].latest.end == day+3)
    let shifted = try p.movingPhase(first:1,depth:nil,to:day+7,schedule:s)
    let after = try Schedule(shifted)
    check(after.dates[1] == Span(start:day+7,end:day+9) && after.dates[1] == after.childPhases[1]?.span)
    check(after.dates[5]?.start == day+10 && after.dates[6]?.start == day+7)
    check(after.dates[7]?.end == day+9 && after.dates[8]?.end == day+7)
    check(shifted.tasks.map(\.links) == p.tasks.map(\.links) && shifted.tasks[0] == p.tasks[0])
    check(after.pending == [9])
    let split = try shifted.dissolvingPhase(first:1,depth:nil,schedule:after)
    check(try Schedule(split).dates[1]?.start == day-70 && split.tasks[0] == p.tasks[0])
    p.tasks[5].fixed = Span(start:day+4,end:day+7)
    rejects { _ = try p.movingPhase(first:1,depth:nil,to:day+7,schedule:Schedule(p)) }
    var tooLate = p
    tooLate.tasks[3].duration = 4
    rejects { try Schedule(tooLate).validatePhaseEdit(from:Schedule(p)) }
    p.tasks[5].fixed = nil
    p.tasks[2].remaining = 5
    p.tasks[2].asOf = day
    let forecast = try Schedule(p)
    check(forecast.forecast[1] == day+7 && forecast.forecast[5] == day+9)
    p.tasks[2].unscheduled = true
    p.tasks[3].unscheduled = true
    check(try Schedule(p).pending.count == p.tasks.count)
    // A legacy, indirect phase loop must not disable independent phase dates.
    var legacy = shifted
    legacy.tasks.append(contentsOf:[
        Task(id:10,title:"旧阶段",duration:3),
        Task(id:11,title:"等待外部",links:try Link.parse("12FS"),parentId:10),
        Task(id:12,title:"等待旧阶段",links:try Link.parse("10FS"))
    ])
    legacy.nextId = 13
    let recovered = try Schedule(legacy)
    check(recovered.phaseConflict == [10,11,12] && recovered.dates[5] == after.dates[5])
    rejects { _ = try legacy.movingPhase(first:10,depth:nil,to:day+10,schedule:recovered) }
    rejects { try recovered.validatePhaseEdit(from:after) }
    try recovered.validatePhaseEdit(from:recovered)
    let archived = Plan(version:4,name:"原任务暂停跟进",start:day,calendar:calendar,nextId:4,tasks:[
        Task(id:1,title:"旧前置",progress:100),
        Task(id:2,title:"原来已开始的阶段",links:try Link.parse("1FS"),progress:30),
        Task(id:3,title:"实际工作",parentId:2)
    ])
    let reopened = try archived.applying([PlanEdit(op:"update",id:1,fields:["progress":"0"])]).plan
    check(try Schedule(reopened).progressChecks(2).progressConflict == nil)
    let ungrouped = try reopened.dissolvingPhase(first:2,depth:nil,schedule:Schedule(reopened))
    check(try Schedule(ungrouped).progressChecks(2).progressConflict != nil)
}

private func testPhaseEvents(_ day:Day) throws {
    let calendar = WorkCalendar(preset:"none")
    let plan = Plan(version:4,name:"阶段作为前置",start:day,calendar:calendar,nextId:10,tasks:[
        Task(id:1,title:"生产",owner:"甲",duration:20),
        Task(id:2,title:"装配",owner:"甲",parentId:1),
        Task(id:3,title:"领料",owner:"甲",links:try Link.parse("1FS"),parentId:2),
        Task(id:4,title:"核验",parentId:1),
        Task(id:5,title:"等待完成",links:try Link.parse("1FS")),
        Task(id:6,title:"等待开始",links:try Link.parse("1SS")),
        Task(id:7,title:"完成后完成",links:try Link.parse("1FF")),
        Task(id:8,title:"开始后完成",links:try Link.parse("1SF")),
        Task(id:9,title:"实际完工间隔",links:try Link.parse("1FS+1"))
    ])
    func update(_ id:Int,_ fields:Fields) -> PlanEdit { PlanEdit(op:"update",id:id,fields:fields) }
    let before = try Schedule(plan), start = ["status":"进行中"], finish = ["progress":"100"]
    check(before.progressChecks(3).startBlocker == nil && before.progressBlocker(3,completing:true) == nil)
    check(before.progressChecks(5).startBlockerIds == [1] && before.progressBlocker(6,completing:false) != nil)
    check(before.progressChecks(7).startBlocker == nil && before.progressBlocker(7,completing:true) != nil)
    check(before.progressChecks(8).startBlocker == nil && before.progressBlocker(8,completing:true) != nil)
    let ready = try before.readiness(on:day,calendar:calendar)
    check(!ready.ready.contains(1) && !ready.ready.contains(2) && ready.ready.contains(3))
    check(ready.unlocks[1] == nil && before.conflicts().isEmpty && before.compressionCandidates().isEmpty)
    rejects { _ = try plan.applying([update(5,start)]) }
    rejects { _ = try plan.applying([update(6,start)]) }
    let started = try plan.applying([update(6,start),update(8,finish),update(3,start)]).plan
    let active = try Schedule(started)
    check(active.childPhases[1]?.progress == 0 && active.progressBlocker(6,completing:false) == nil)
    check(active.progressChecks(8).progressConflict == nil && active.progressChecks(5).startBlockerIds == [1])
    rejects { _ = try started.applying([update(3,["progress":"0"])]) }
    rejects { _ = try started.applying([update(3,finish),update(5,start)]) }
    let partial = try started.applying([update(3,["actual":day.description])]).plan
    check(try Schedule(partial).readiness(on:day,calendar:calendar).unlocks[4]?.contains(5) == true)
    let done = try partial.applying([update(5,start),update(7,finish),update(4,["actual":(day+1).description])]).plan
    let complete = try Schedule(done)
    check(complete.progressChecks(5).startBlocker == nil && complete.progressChecks(7).finishBlocker == nil)
    check(complete.progressChecks(9).progressTimingNote?.contains((day+1).description) == true)
    check(done.tasks[0] == plan.tasks[0] && done.tasks[1] == plan.tasks[1])
    rejects { _ = try done.applying([update(4,["progress":"0","actual":"auto"])]) }
    var restored = try done.applying([PlanEdit(op:"dissolve-phase",id:1,fields:[:])]).plan
    check(restored.tasks[2].links == plan.tasks[2].links && restored.tasks[2].progress == 100)
    check(try Schedule(restored).progressChecks(5).progressConflict != nil)
    rejects { _ = try restored.applying([update(5,finish)]) }
    try restored.change("update",id:1,fields:finish)
    check(try Schedule(restored).progressChecks(5).progressConflict == nil)
    var old = plan
    old.tasks[0].progress = 100
    old.tasks[0].actual = day
    check(try Schedule(old).progressBlocker(5,completing:false) != nil)
    rejects { _ = try old.applying([update(5,start)]) }
}
