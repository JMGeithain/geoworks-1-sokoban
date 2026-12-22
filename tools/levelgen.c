/* Level generator and solver for Sokoban (own levels, nothing copied).
 *   levelgen SEED COUNT  -> candidate levels on stdout
 *
 * A room is carved from random rectangles and small wall blocks, the goals
 * are placed, and all states that can be reached from the solved position by
 * PULLING crates are searched breadth first. The number of a state is then
 * its smallest number of pushes (exactly), so every level can be solved and
 * its optimum is known. Of the far states the one whose solution changes
 * between crates most often is taken.
 *
 * Output per level: "L score crates pushes changes w h grid moves"
 * grid: '#' wall, '.' goal, '$' crate, '*' crate on goal, '@' player,
 *       '+' player on goal, '_' floor, '/' between rows
 * moves: u d l r (walk), U D L R (push).
 * Copyright 2026 Johannes Moeller, Syhra - Apache License 2.0 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef uint64_t U;
static U rs; static unsigned rnd(unsigned n){rs^=rs<<13;rs^=rs>>7;rs^=rs<<17;return (rs>>11)%n;}
#define MW 16
#define MH 11
static int W,H,nf,nb; static char g[MH][MW];
static int cell[64],idx[MH*MW],nbr[64][4];           /* floor cells 0..nf-1 */
static const int DX[4]={0,0,-1,1},DY[4]={-1,1,0,0};
#define HS (1u<<22)
#define MAXS 1500000
static U key[HS]; static int val[HS]; static U *st; static int *dist,ns; static unsigned used[MAXS]; 
static unsigned hh(U k){k*=0x9E3779B97F4A7C15ull;return k>>42;}
static int find(U k){unsigned h=hh(k);while(key[h]){if(key[h]==k)return val[h];h=(h+1)&(HS-1);}return -1;}
static int add(U k,int d){unsigned h=hh(k);while(key[h]){if(key[h]==k)return 0;h=(h+1)&(HS-1);}
  if(ns>=MAXS)return -1;key[h]=k;val[h]=ns;used[ns]=h;st[ns]=k;dist[ns++]=d;return 1;}
/* state: box bit set would need 64 bits; sorted 6-bit cells + 6-bit player, +1 bit so it is never 0 */
static U enc(int*b,int p){int s[8];memcpy(s,b,nb*sizeof(int));
  for(int i=1;i<nb;i++)for(int j=i;j&&s[j]<s[j-1];j--){int t=s[j];s[j]=s[j-1];s[j-1]=t;}
  U k=1;for(int i=0;i<nb;i++)k=k<<6|s[i];return k<<6|p;}
static void dec(U k,int*b,int*p){*p=k&63;k>>=6;for(int i=nb-1;i>=0;i--){b[i]=k&63;k>>=6;}}
static U reach(U box,int p,int*mn){U r=1ull<<p;int q[64],a=0,e=0;q[e++]=p;*mn=p;
  while(a<e){int c=q[a++];if(c<*mn)*mn=c;for(int d=0;d<4;d++){int n=nbr[c][d];if(n>=0&&!((r|box)>>n&1)){r|=1ull<<n;q[e++]=n;}}}return r;}
static int walk(U box,int a,int b,char*o){int pr[64],pd[64],q[64],x=0,e=0;memset(pr,-1,sizeof pr);pr[a]=a;q[e++]=a;
  while(x<e){int c=q[x++];if(c==b)break;for(int d=0;d<4;d++){int n=nbr[c][d];if(n>=0&&pr[n]<0&&!(box>>n&1)){pr[n]=c;pd[n]=d;q[e++]=n;}}}
  if(pr[b]<0)return -1;int l=0;char t[64];while(b!=a){t[l++]="udlr"[pd[b]];b=pr[b];}for(int i=0;i<l;i++)o[i]=t[l-1-i];return l;}

static int room(int want){
  W=5+rnd(6)+2;H=4+rnd(4)+2;if(W>MW)W=MW;if(H>MH)H=MH;memset(g,'#',sizeof g);
  int n=2+rnd(3);
  for(int i=0;i<n;i++){int w=2+rnd(W-4),h=2+rnd(H-4);if(w>W-2)w=W-2;if(h>H-2)h=H-2;int x=1+rnd(W-1-w),y=1+rnd(H-1-h);
    for(int yy=y;yy<y+h;yy++)for(int xx=x;xx<x+w;xx++)g[yy][xx]=' ';}
  n=1+rnd(5);
  for(int i=0;i<n;i++){int x=1+rnd(W-2),y=1+rnd(H-2),t=rnd(4);g[y][x]='#';if(t==1&&x+1<W-1)g[y][x+1]='#';if(t==2&&y+1<H-1)g[y+1][x]='#';}
  nf=0;for(int y=0;y<H;y++)for(int x=0;x<W;x++)if(g[y][x]==' ')nf++;
  if(nf<want||nf>62||nf<8)return 0;
  /* no floor cell in a dead-end corridor longer than one */
  nf=0;for(int y=0;y<H;y++)for(int x=0;x<W;x++){idx[y*MW+x]=-1;if(g[y][x]==' '){idx[y*MW+x]=nf;cell[nf++]=y*MW+x;}}
  int open=0;
  for(int i=0;i<nf;i++){int k=0;for(int d=0;d<4;d++){nbr[i][d]=idx[cell[i]+DX[d]+DY[d]*MW];k+=nbr[i][d]>=0;}if(k==1)open++;}
  if(open>2)return 0;
  int m;U r=reach(0,0,&m);if(__builtin_popcountll(r)!=nf)return 0;
  /* big empty areas are dull: at most one 3x4 block */
  int big=0;for(int y=1;y+3<H;y++)for(int x=1;x+2<W-1;x++){int ok=1;for(int a=0;a<3&&ok;a++)for(int b=0;b<3;b++)if(g[y+a][x+b]!=' '){ok=0;break;}big+=ok;}
  return big<=3;}
int main(int c,char**v){rs=strtoull(v[1],0,0)*0x1234567ull+99991;for(int i=0;i<20;i++)rnd(2);int cnt=atoi(v[2]);nb=atoi(v[3]);
  st=malloc(MAXS*sizeof(U));dist=malloc(MAXS*sizeof(int));
  static char sol[4000];static char bestsol[4000];
  while(cnt-->0){
    while(!room(8+nb*4));
    int goals[8];U gs=0;int tries=0,cl=rnd(3);
    for(int i=0;i<nb;){int p;if(i&&cl&&tries++<200){int o=goals[rnd(i)];p=nbr[o][rnd(4)];if(p<0)continue;}else p=rnd(nf);if(gs>>p&1)continue;goals[i++]=p;gs|=1ull<<p;}
    for(int i=0;i<ns;i++)key[used[i]]=0; ns=0;
    U left=((nf==64)?~0ull:(1ull<<nf)-1)&~gs;int over=0;
    while(left){int p=__builtin_ctzll(left),m;U r=reach(gs,p,&m);left&=~r;add(enc(goals,m),0);}
    int b[8],p;
    for(int i=0;i<ns&&!over;i++){dec(st[i],b,&p);U box=0;for(int j=0;j<nb;j++)box|=1ull<<b[j];int m;U r=reach(box,p,&m);int d0=dist[i];
      for(int j=0;j<nb&&!over;j++){int o=b[j];for(int d=0;d<4;d++){ /* pull crate j in direction d: player beside it, steps back */
          int a=nbr[o][d];if(a<0||!(r>>a&1))continue;int q=nbr[a][d];if(q<0||(box>>q&1))continue;
          U nbx=(box&~(1ull<<o))|1ull<<a;int mm;b[j]=a;reach(nbx,q,&mm);if(add(enc(b,mm),d0+1)<0)over=1;b[j]=o;}}}
    if(over)continue;
    int mx=dist[ns-1];if(mx<3)continue;
    double bs=-1;int bi=-1,bch=0;
    for(int t=0;t<60;t++){int i;
      int k=0;do i=ns-1-rnd(ns<400?ns:400);while(dist[i]<mx*0.75&&++k<50);
      if(dist[i]<mx*0.7)continue;
      dec(st[i],b,&p);int on=0;for(int j=0;j<nb;j++)on+=gs>>b[j]&1;if(on>nb/2)continue; if(nb<3&&on)continue;
      /* play the optimal solution, staying with the same crate where possible */
      int l=0,ch=0,last=-1;U box=0;for(int j=0;j<nb;j++)box|=1ull<<b[j];int m;U r=reach(box,p,&m);
      int start=-1;{int far=rnd(nf);for(int z=0;z<nf;z++){int y=(far+z)%nf;if(r>>y&1){start=y;break;}}}
      int pl=start,dd=dist[i],bad=0,sq=0;
      while(dd>0){int fj=-1,fd=0;
        for(int pass=0;pass<2&&fj<0;pass++)for(int j=0;j<nb&&fj<0;j++){if(pass==0&&b[j]!=last)continue;for(int d=0;d<4;d++){int f=nbr[b[j]][d],e=nbr[b[j]][d^1];
          if(f<0||e<0||(box>>f&1)||!(r>>e&1))continue;int o=b[j];U nx=(box&~(1ull<<o))|1ull<<f;int mm;b[j]=f;reach(nx,o,&mm);int z=find(enc(b,mm));b[j]=o;
          if(z>=0&&dist[z]==dd-1){fj=j;fd=d;break;}}}
        if(fj<0){bad=1;break;}
        int o=b[fj],e=nbr[o][fd^1];int w=walk(box,pl,e,sol+l);if(w<0){bad=1;break;}l+=w;sol[l++]="UDLR"[fd];
        if(o!=last){ch++;}
        b[fj]=nbr[o][fd];last=b[fj];box=(box&~(1ull<<o))|1ull<<b[fj];pl=o;int mm;r=reach(box,pl,&mm);dd--;if(l>1500){bad=1;break;}}
      (void)sq;if(bad)continue;
      double s=ch*3.0+dist[i]*0.6-nf*0.35;
      if(s>bs){bs=s;bi=i;bch=ch;sol[l]=0;strcpy(bestsol,sol);cell[63]=start;}
    }
    if(bi<0)continue;
    dec(st[bi],b,&p);U box=0;for(int j=0;j<nb;j++)box|=1ull<<b[j];p=cell[63];
    printf("L %.1f %d %d %d %d %d ",bs,nb,dist[bi],bch,W,H);
    for(int y=0;y<H;y++){for(int x=0;x<W;x++){int i=idx[y*MW+x];char ch;if(i<0)ch='#';else{int go=gs>>i&1;ch=(box>>i&1)?(go?'*':'$'):i==p?(go?'+':'@'):go?'.':'_';}putchar(ch);}if(y<H-1)putchar('/');}
    printf(" %s\n",bestsol);fflush(stdout);
  }}
