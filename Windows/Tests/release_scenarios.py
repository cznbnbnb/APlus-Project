"""Exercise the Windows release and an optional previous CLI in the same disposable profile."""
import argparse
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile
import zipfile

parser=argparse.ArgumentParser()
parser.add_argument('--previous',type=Path,help='Path to the official Windows 2.9.2 CLI')
parser.add_argument('--distribution',type=Path,default=Path(__file__).resolve().parents[1]/'Dist/APlus Project')
opts=parser.parse_args()
app=opts.distribution.resolve()
current=app/'aplus-project.exe'
with tempfile.TemporaryDirectory(prefix="aplus-versions-") as folder:
    root=Path(folder)
    env=dict(os.environ,APLUS_PROJECT_HOME=str(root/'private'),HOME=folder,USERPROFILE=folder)
    def invoke(*params,exe=current,payload=None):
        p=subprocess.run([exe,*map(str,params)],input=(json.dumps(payload)+'\n').encode() if payload else None,
                         capture_output=True,env=env,timeout=30)
        assert not p.returncode,(p.stderr[:240],p.stdout[:240])
        result=json.loads(p.stdout)
        assert result.get('ok'),result.get('error')
        return result
    def bridge(action,exe=current,**opts):
        return invoke('--desktop',exe=exe,payload=dict(action=action,**opts))

    if opts.previous:
        old=opts.previous.resolve()
        assert invoke('capabilities',exe=old)['version']=='2.9.2'
        raw=json.loads((app/'Examples/Review.aproj').read_bytes())
        base=bridge('save',old,plan=raw)
        path=base['file']
        invoke('update',path,6,'--owner','旧版经办人',exe=old)
        invoke('history',path,'--name','试产基线',exe=old)
        bridge('membership',old,section=1,restore=True,items=[{'file':path}])
        before=bridge('history',old,file=path)['versions']
        start=Path(path).read_bytes()
        entry=bridge('home')['projects'][0]
        assert entry['starred'] and entry['draft'] and not entry['unreadChange']
        assert bridge('history',file=path)['versions']==before
        loaded=bridge('load',file=path)
        assert loaded['tasks'][5]['owner']=='旧版经办人' and Path(path).read_bytes()==start
        invoke('update',path,6,'--owner','新版经办人')
        assert bridge('home')['projects'][0]['unreadChange']
        assert len(bridge('history',file=path)['versions'])==len(before)+1
        assert bridge('version',file=path,number=len(before))['tasks'][5]['owner']=='旧版经办人'
        print('2.9.2 local library retains draft, star,',len(before),'historic versions, old schema and new unread state OK')
    f=root/'试产评审.aproj'
    shutil.copyfile(app/'Examples/Review.aproj',f)
    suggestion=app/'Examples/Review-suggestions.json'
    args=['review',f,suggestion,'--ids','6,17','--columns','duration']
    before=f.read_bytes()
    both=invoke(*args)
    first=invoke(*args,'--groups',1)
    assert both['impact']['afterEnd']=='2026-12-31' and first['impact']['afterEnd']=='2026-12-30'
    assert before==f.read_bytes()
    invoke(*args,'--groups',1,'--apply')
    assert invoke('get',f,6)['task']['duration']==6 and invoke('get',f,17)['task']['duration']==2
    print('Review group preview 2026-12-31 -> 2026-12-30 and selected-only commit OK')
    plan=json.loads((app/'Shared/Fixtures/Fields.aproj').read_bytes())
    packet=bridge('package',plan=plan,ids=[4,12,9],name='复用',exact=True)['package']
    result=bridge('reuse',plan=plan,package=packet,at={'after':'9'})
    assert len(result['tasks'])==6 and len(set(x['id'] for x in result['tasks']))==6
    tail=result['plan']['tasks'][3:]
    assert tail[1]['links'][0]['id']==tail[0]['id'] and tail[2]['links'][0]['id']==tail[1]['id']
    assert tail[1]['values']==plan['tasks'][1]['values']
    print('v5 task group stable fields, regenerated IDs and internal dependencies OK')
    invoke('update',f,6,'--owner','SECRETNAME','--note','SECRETNOTE')
    xlsx=root/'external.xlsx'
    invoke('export',f,xlsx,'--external')
    with zipfile.ZipFile(xlsx) as workbook:
        body=b''.join(workbook.read(n) for n in workbook.namelist())
        assert b'SECRETNAME' not in body and b'SECRETNOTE' not in body
    print('External Excel export omits test owner and note in archive OK')
    delivered=root/'交付版.aproj'
    edition=bridge('edition',plan=plan,edition={'enabled':True,'number':3})
    bridge('save',file=str(delivered),plan=edition['plan'])
    assert bridge('load',file=str(delivered))['plan']['edition']=={'enabled':True,'number':3}
    print('V03 survives export and reopen OK')

    # Calendar and row references in a staged preview must stay isolated.
    from datetime import date,timedelta
    day=date.today()-timedelta(days=20)
    test={'version':2,'calendar':{'preset':'none','holidays':[],'weekend':[0,6],'workdays':[]},
          'name':'跨行依赖','nextId':6,'start':day.isoformat(),
          'tasks':[dict(id=i,links=[],progress=0,phase='',title=f'任务 {i}',duration=1,owner='',note='') for i in range(1,6)]}
    links=bridge('taskTool',plan=test,command='chain',ids=[4,2,5])['plan']
    spliced=bridge('splice',plan=links,id=3,**{'from':2,'to':4})
    assert [t['rowPred'] for t in spliced['tasks']][2:4]==['2FS','3FS']
    print('Desktop splice 2 -> 3 -> 4 preserves both ends OK')
    due=(date.today()-timedelta(days=3)).isoformat()
    task=test['tasks'][1]
    task['due']=due
    test['tasks'][0]['progress']=100
    tomorrow=(date.today()+timedelta(days=1)).isoformat()
    test['tasks'][4]['due']=tomorrow
    test['start']='2001-01-01'
    schema={'names':{},'statesByName':{},'business':[],'columns':[],'showLate':True}
    rows=bridge('schema',plan=test,fields=schema)['tasks']
    assert rows[1]['overdue']==3 and rows[2]['overdue']>3
    assert not rows[0].get('overdue') and not rows[4].get('overdue')
    print('Overdue uses due date then scheduled end, excludes completed and future commitments OK')

    # Issue 13. Exercise the installed bridge using only embedded fixtures and a disposable library.
    sample=json.loads((app/'Examples/Review.aproj').read_bytes())
    def preview(plan,task_id,**fields):
        return bridge("preview",plan=plan,edits=[dict(op="update",id=task_id,fields=fields)])
    def sources(plan):
        return {v['id']:v for v in bridge('analysis',plan=plan,report='sources')['rows']}
    assert sources(sample)[2]['waits'][0]['key']=='1SS'
    flexible=preview(sample,2,buffer='1SS')['plan']
    assert sources(flexible)[2]['waits'][0]['buffer']
    assert not sources(preview(flexible,2,buffer='')['plan'])[2]['waits'][0]['buffer']
    old=json.loads(json.dumps(sample))
    old['tasks'][0]['start']='2026-11-23'
    assert sources(old)[1]['legacy']=='2026-11-23'
    assert preview(old,1,start=sources(old)[1]['legacy'])['tasks'][0]['start']=='2026-11-23'
    exception=preview(sample,6,**{'extra-days':'2026-12-12','due':'2026-12-21'})
    t=exception['tasks'][5]
    assert (t['extraDays'],t['due'],t['end'])==(['2026-12-12'],'2026-12-21','2026-12-17')
    assert preview(exception['plan'],6,**{'extra-days':''})['tasks'][5]['end']=='2026-12-18'
    pending=preview(sample,6,start='pending')
    assert pending['tasks'][5]['scheduling']=='待排'
    assert preview(pending['plan'],6,start='auto')['end']=='2027-01-06'
    print('Schedule source, legacy date, one-off workday, due, buffer and pending/auto OK')
    insights=bridge('insights',plan=sample,fields={'date':'2026-12-21'})
    clash=next(x for x in insights['overlap'] if set(x['ids'])=={5,10})
    assert (clash['start'],clash['end'],clash['workdays'])==('2026-12-09','2026-12-11',3)
    tracking=bridge('inspectFile',file=str(app/'Shared/Fixtures/Tracking.aproj'))
    execution={x['id']:x for x in tracking['tasks']}
    assert execution[4]['actual']=='2026-12-11'
    assert (execution[12]['asof'],execution[12]['remaining'],execution[12]['forecast'])==('2026-12-18',2,'2026-12-21')
    for source in (sample,bridge('inspectFile',file=str(app/'Shared/Fixtures/Mixed.aproj'))['plan']):
        for candidate in bridge('analysis',plan=source,report='compression')['rows']:
            reduced=preview(source,candidate['id'],duration=str(candidate['duration']))
            assert reduced['end']==candidate['end']
    print('Conflict IDs and working days, actual and forecast fields, independent compression dates OK')
    brief=root/'single.pdf'
    invoke('export',str(app/'Examples/Review.aproj'),str(brief),'--brief','--ids','6')
    data=brief.read_bytes()
    assert data.startswith(b'%PDF') and data.count(b'/Type /Page ')==1
    print('Single selected non-milestone exports one PDF page OK')
