import json
d=json.load(open('ios/PrismKit/Tests/PrismKitTests/Fixtures/search_fixture.json',encoding='utf-8'))
s=d['contents']['tabbedSearchResultsRenderer']['tabs'][0]['tabRenderer']['content']['sectionListRenderer']['contents']
def ep_summary(ep):
    if not isinstance(ep,dict): return None
    if 'browseEndpoint' in ep:
        b=ep['browseEndpoint']; return 'browse:'+str(b.get('browseId'))
    if 'watchEndpoint' in ep: return 'watch:'+str(ep['watchEndpoint'].get('videoId'))
    return list(ep.keys())[:4]
items=[]
for sec in s:
    if 'itemSectionRenderer' in sec:
        for it in sec['itemSectionRenderer']['contents']:
            if 'musicResponsiveListItemRenderer' in it: items.append(it['musicResponsiveListItemRenderer'])
for idx in [1,9,10,12,14,15,17,23]:
    r=items[idx-1]
    cols=r['flexColumns']
    t=[x.get('text','') for x in cols[0]['musicResponsiveListItemFlexColumnRenderer']['text'].get('runs',[])]
    t2=[x.get('text','') for x in cols[1]['musicResponsiveListItemFlexColumnRenderer']['text'].get('runs',[])] if len(cols)>1 else []
    print('---',idx,t,'|',''.join(t2))
    print('  top nav:', ep_summary(r.get('navigationEndpoint',{}).get('clickTrackingParams') and r.get('navigationEndpoint')), json.dumps(r.get('navigationEndpoint'))[:220])
    if 'overlay' in r:
        print('  overlay keys:', list(r['overlay'].keys()), json.dumps(r['overlay'])[:380])
# look for length/duration keys inside item 1
r=items[0]
found=[]
def walk(o,path=''):
    if isinstance(o,dict):
        for k,v in o.items():
            if any(w in k.lower() for w in ['duration','length','seconds']): found.append((path+'/'+k, str(v)[:80]))
            walk(v,path+'/'+k)
    elif isinstance(o,list):
        for i,v in enumerate(o): walk(v,path+f'[{i}]')
walk(r)
print('duration-ish keys in song item:', found[:10])
# card
card=s[0]['musicCardShelfRenderer']
print('card ontap:', ep_summary(card.get('onTap')))
print('card contents:')
for c in card.get('contents',[]):
    for k,v in c.items():
        if k=='musicResponsiveListItemRenderer':
            cols=v['flexColumns']; print('  song:', [x.get('text') for x in cols[0]['musicResponsiveListItemFlexColumnRenderer']['text'].get('runs',[])], [x.get('text') for x in cols[1]['musicResponsiveListItemFlexColumnRenderer']['text'].get('runs',[])], 'nav', ep_summary(v.get('navigationEndpoint')))
        else: print('  ',k)
