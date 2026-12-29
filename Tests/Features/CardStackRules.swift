import Foundation

func testCardStackRules() throws {
    // Round-trip Windows' wire format. Geometry requests return a projection
    // or proposed document fragment, never a changed project token.
    var plan = Plan.agileSample()
    let preview = try desktop(["action":"preview","plan":object(plan)])
    let token = preview["token"] as! String
    func layout(_ fields:SheetJSON = [:],token:String) throws -> SheetJSON {
        var args = fields
        args["action"] = "cardLayout"; args["token"] = token; args["columns"] = 3
        let data = try JSONSerialization.data(withJSONObject:args)
        let reply = try desktop(JSONSerialization.jsonObject(with:data) as! SheetJSON)
        return try JSONSerialization.jsonObject(with:JSONSerialization.data(withJSONObject:reply)) as! SheetJSON
    }
    func result(_ fields:SheetJSON,token:String) throws -> CardWorkspace {
        let reply = try layout(fields,token:token)
        return try JSONDecoder().decode(CardWorkspace.self,from:JSONSerialization.data(withJSONObject:reply["workspace"]!))
    }
    let raw = try layout(token:token)
    check((raw["points"] as! SheetJSON).isEmpty && raw["plan"]==nil && raw["token"]==nil)
    let pair = try layout(["operation":"stack","ids":[2],"target":1,"visible":[1,2]],token:token)
    let saved = try desktop(["action":"cardWorkspace","workspace":pair["workspace"]!,"token":token])
    let pairToken = saved["token"] as! String
    let three = try layout(["operation":"stack","ids":[3],"target":1,"visible":[1,2,3]],token:pairToken)
    let group = try desktop(["action":"cardWorkspace","workspace":three["workspace"]!,"token":pairToken])
    let groupToken = group["token"] as! String
    let grouped = cachedPlan(groupToken)!
    check(grouped.cardWorkspace?.stacks==[.init(ids:[1,2,3])] && cachedPlan(token)==plan)
    check(grouped.cardWorkspace?.positions["1"] == .init(x:14,y:14))
    let moved = try result(["operation":"move","ids":[2],"point":["x":804,"y":432],"visible":[1,2,3]],token:groupToken)
    check(moved.positions["1"] == .init(x:804,y:432) && moved.positions["2"] == .init(x:1094,y:432))
    check(moved.stacks==grouped.cardWorkspace?.stacks)
    for op in ["move","take","split","arrange"] {
        rejects { _ = try layout(["operation":op,"ids":[2],"visible":[1,2]],token:groupToken) }
    }
    rejects { _ = try layout(["operation":"stack","ids":[4],"target":1,"visible":[1,2,4]],token:groupToken) }
    rejects { _ = try layout(["operation":"stack","ids":[4,5],"visible":[4]],token:groupToken) }
    rejects { _ = try layout(["operation":"take","ids":[2,3],"visible":[1,2,3]],token:groupToken) }
    let separated = try result(["operation":"take","ids":[2],"point":["x":821,"y":607],"visible":[1,2,3]],token:groupToken)
    check(separated.stacks == [.init(ids:[1,3])] && separated.positions["2"] == .init(x:821,y:607))
    let partial = try result(["operation":"arrange","ids":[2,4],"visible":[2,4]],token:groupToken)
    check(partial.positions["4"] == .init(x:14,y:205) && partial.stacks==grouped.cardWorkspace?.stacks)
    for i in 1...3 { check(partial.positions[String(i)]==grouped.cardWorkspace?.positions[String(i)]) }
    check(cachedPlan(groupToken)==grouped && grouped.externalCopy.cardWorkspace==nil)

    // Force an old coincident pair, a blocked default grid cell and a
    // filtered arrangement among 20,000 cards.
    plan.tasks = (1...20000).map { Task(id:$0,title:"任务 \($0)",unscheduled:true) }
    plan.nextId = 20001
    plan.cardWorkspace = .init(positions:["1":.init(x:14,y:14),"2":.init(x:14,y:14)],
                               notes:[.init(text:"占位",x:14,y:205)])
    let projection = CardLayout(plan,columns:3)
    check(Set(projection.points.values).count==20000)
    let sorted = try projection.applying(.arrange,ids:[20000,19999],visible:[20000,19999])
    let sortedA = sorted.positions["20000"]!, sortedB = sorted.positions["19999"]!
    check(sortedA != sortedB && sortedA.y<=sortedB.y)
    for i in 1...19998 {
        check(projection.points[i] != sortedA && projection.points[i] != sortedB)
    }
    check(sorted.notes==plan.cardWorkspace?.notes && sorted.positions.count==4)
    print("自由板 · Windows 排布协议、筛选保护、拖入取出、两万张卡的占位验证通过")
}
