"""Cross-check signed storage from the inequalities against the archived domain and direct interval endpoints."""
import json, numpy as np
from pathlib import Path as P
def verify():
 records=json.loads(P('../revision/research/intervals.json').read_text())
 result=[]
 for b,B,w in zip(records,[8192,256,4096],[24,12,14]):
    M=b['M'];q=b['q'];k=(q-1)//B;T=1<<(w-1)
    assert M==q*(q-1) and k*B+1==q
    A=1<<([34,17,17][len(result)]-1)
    assert A>k*(B-1) and B*A>q*(B-1)
    assert -k*(B//2)-1 == k*(B//2)-q
    if q==3329:
        def fit(x,d1): return -1024<=k*x-q*((x-d1)//B)<1024
        assert all(fit(x,d1) for x in range(-78,79) for d1 in [-128,-127])
        assert not any(fit(79,d1) for d1 in range(1-B,1))
    d=np.arange(1-B,1,dtype=np.int64)
    L=k*d-(M-d)//B
    U=k*(d+B-1)-(-M-d)//B
    assert np.all(U-L>=k*B)
    lo=np.maximum(1-B,-((B*(T+1)-1-U)//q))
    hi=np.minimum(0,(L+B*(T-1-k*(B-1)))//q)
    diff=total=accepted=0
    for i in range(0,B,64):
        sl=slice(i,i+64)
        left=k*d-(U[sl,None]-d)//B
        right=k*(d+B-1)-(L[sl,None]-d)//B
        ok=(left>=-T)&(right<T)
        by_bounds=(d>=lo[sl,None])&(d<=hi[sl,None])
        diff+=int(np.count_nonzero(ok!=by_bounds));total+=ok.size;accepted+=int(ok.sum())
    assert total==b['pairs'] and diff==0
    rows={}
    for label,j in [('C',B//2-1),('U',B-1)]:
        assert [L[j],U[j]]==b['variants'][label+'C'][:2]
        rows[label]=[int(lo[j]),int(hi[j])]
        assert lo[j]<=-B//2<=hi[j]<0
    result.append(dict(q=q,width=w,d2=rows,checks=total,fit=accepted,mismatches=diff))
 assert result[1]['d2']=={'C':[-144,-112],'U':[-143,-111]}
 print(result)
 P('reports/width_check.json').write_text(json.dumps(result,indent=2)+'\n')
if __name__=='__main__':verify()
