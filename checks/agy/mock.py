#!/usr/bin/env python3
"""Deterministic fake ACP peer, never invokes Google services."""
import json, os, sys

def emit(**data):
    print(json.dumps(dict(jsonrpc='2.0', **data)), flush=True)

def note(sid, what, **fields):
    emit(method='session/update', params=dict(sessionId=sid,update=dict(sessionUpdate=what, **fields)))

def options(o):
    return dict(configOptions=[dict(id=k,currentValue=o[k],options=[dict(value=x,name=x) for x in vals]) for k,vals in dict(model=['gemini-test','gemini-2','claude-test'],thought_level=['low','high'], mode=['default','plan']).items()])

if sys.argv[1]=='usage':
    groups=[dict(name=n,buckets=[dict(window='weekly', remaining_fraction=v),dict(window='5h',remaining_fraction=.678)]) for n,v in [('Gemini Models',.05),('Claude and GPT', .46)]]
    print(json.dumps(dict(command=dict(data=dict(groups=groups)))))
    sys.exit(0)

assert sys.argv[1:4] == ['acp','--process-per-session','--disable-telemetry']
flag=sys.argv[-1]
assert flag in ('--sandbox','--dangerously-skip-permissions','--cli_log_file=/dev/null')
if flag=='--dangerously-skip-permissions': assert sys.argv[4]=='--sandbox=false'
sessions,turns={},{}
counter=0
for line in sys.stdin:
    m=json.loads(line)
    method,p,rid=m.get('method'),m.get('params',{}),m.get('id')
    sid=p.get('sessionId')
    result={}
    if method=='initialize':
        result=dict(protocolVersion=1,agentCapabilities=dict(loadSession=True))
    elif method=='session/list':
        result=dict(sessions=[dict(sessionId='loaded',title='Existing session',cwd=p['cwd']),dict(sessionId='outside',title='Other project',cwd='/other')])
    elif method in ('session/load','session/new','session/fork','session/resume'):
        if method=='session/fork': assert sid and flag=='--cli_log_file=/dev/null'
        if method=='session/load' and sid=='handoff':
            note(sid,'user_message_chunk',content=dict(type='text',text='hidden '))
            note(sid,'usage_update',used=45,size=1024)
            note(sid,'user_message_chunk',content=dict(type='text',text='context'))
            note(sid,'agent_message_chunk',content=dict(type='text',text='ready'))
            note(sid,'user_message_chunk',content=dict(type='text',text='second hidden'))
        elif method=='session/load':
            note(sid,'user_message_chunk',content=dict(type='text',text='history'))
            note(sid,'agent_message_chunk',content=dict(type='text',text='latest'))
        elif method!='session/resume':
            counter+=1;sid=str(os.getpid())+'-'+str(counter);result['sessionId']=sid
        state=sessions[sid]=dict(model='claude-test',thought_level='high',mode='default',side=method=='session/fork')
        if sid=='handoff': state['model']='gemini-test'
        result.update(options(state),modes=dict(currentModeId='default'))
    elif method=='session/set_mode':
        sessions[sid]['mode']=p['modeId']
        note(sid,'current_mode_update',currentModeId=p['modeId'])
    elif method=='session/set_config_option':
        sessions[sid][p['configId']]=p['value']
        result=options(sessions[sid])
        note(sid,'config_option_update',**result)
    elif method=='session/prompt':
        state=sessions[sid]
        assert state['model'].startswith('gemini')
        turns[sid]=rid
        prompt=p['prompt'][0]['text']
        if prompt=='wait':
            note(sid,'agent_message_chunk',content=dict(type='text',text='pending'));continue
        if sid=='handoff':
            assert prompt=='actual hidden payload'
            note(sid,'agent_message_chunk',content=dict(type='text',text='confirmed'))
            emit(id=rid,result=dict(stopReason='end_turn'))
            continue
        if prompt=='independent review':
            assert not state['side'] and state['mode']=='plan' and flag=='--cli_log_file=/dev/null'
        elif state['side']:
            assert state['mode']=='plan' and 'pending' in prompt and 'side check' in prompt
        else:
            assert p['prompt'][1]==dict(type='image',mimeType='image/png',data='YWJj')
        emit(id='ask'+sid,method='session/request_permission',params=dict(sessionId=sid,toolCall=dict(title='Test permission'),options=[dict(kind='allow_once',optionId='one')]))
        continue
    elif not method and rid.startswith('ask'):
        sid=rid[3:]
        assert m['result']['outcome']['outcome']=='cancelled'
        rid=turns.pop(sid)
        note(sid,'tool_call',toolCallId='check',title='task',status='in_progress')
        note(sid,'tool_call_update',toolCallId='check',status='completed',content=[dict(type='diff',oldText='old\n',newText='new\n',path='test.txt')])
        for part in ['stream','ing']:note(sid,'agent_message_chunk',content=dict(type='text',text=part))
        result=dict(stopReason='end_turn')
    elif method=='session/cancel':
        rid=turns.pop(sid);result=dict(stopReason='cancelled')
    elif method=='session/close':
        sessions.pop(sid,None)
    else:
        raise ValueError(method)
    emit(id=rid,result=result)
