#include <stdio.h>
#include <stdlib.h>
#include <math.h>
typedef struct{double x,y,z;}V; static double dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
static V nrm(V a){double l=sqrt(dot(a,a));return(V){a.x/l,a.y/l,a.z/l};}
static double hs(int x,int y,int z){unsigned h=x*374761393u+y*668265263u+z*2147483647u;h=(h^(h>>13))*1274126177u;h^=h>>16;return(h&0xffffff)/16777215.;}
static double ns(V p){int X=floor(p.x),Y=floor(p.y),Z=floor(p.z);double f=p.x-X,g=p.y-Y,h=p.z-Z;f=f*f*(3-2*f);g=g*g*(3-2*g);h=h*h*(3-2*h);double r=0;for(int i=0;i<8;i++)r+=hs(X+(i&1),Y+((i>>1)&1),Z+(i>>2))*((i&1)?f:1-f)*((i&2)?g:1-g)*((i&4)?h:1-h);return r;}
static double fbm(V p,double s,int o){double a=.5,r=0;for(int i=0;i<o;i++){r+=a*ns((V){p.x*s+9,p.y*s+5,p.z*s+3});s*=2.03;a*=.5;}return r;}
#define N 520
static V c[N];static double cr[N],cd[N];
static double ss(double a,double b,double x){x=(x-a)/(b-a);x=x<0?0:x>1?1:x;return x*x*(3-2*x);}
static double H(V p){double h=.042*fbm(p,3,8)+.006*fbm(p,24,4);for(int i=0;i<N;i++){double q=dot(p,c[i]);if(q<cos(cr[i]*1.7))continue;double d=acos(q>1?1:q)/cr[i];double b=d<1?(d*d-1)*.9:0;double rim=exp(-pow((d-1)/.16,2))*.22;h+=cd[i]*(ss(0,1,(b+1)*1.0)-1+rim)*(d<1.7);}return h;}
int main(){srand48(21);for(int i=0;i<N;i++){double z=2*drand48()-1,t=6.28318*drand48(),r=sqrt(1-z*z);c[i]=(V){r*cos(t),r*sin(t),z};double u=drand48();cr[i]=.014*pow(1-u*.985,-.50);if(cr[i]>.13)cr[i]=.13;cd[i]=cr[i]*(.05+.09*drand48());}
 int W=1536,Hh=768;unsigned char*o=malloc(W*Hh*3);
 for(int y=0;y<Hh;y++)for(int x=0;x<W;x++){double lon=(x+.5)/W*6.283185307,lat=(.5-(y+.5)/Hh)*3.14159265;V p={sin(lon)*cos(lat),sin(lat),cos(lon)*cos(lat)};V t={cos(lon),0,-sin(lon)},b={p.y*t.z-p.z*t.y,p.z*t.x-p.x*t.z,p.x*t.y-p.y*t.x};
  double d=.0045,h=H(p),g1=(H(nrm((V){p.x+t.x*d,p.y+t.y*d,p.z+t.z*d}))-h)/d,g2=(H(nrm((V){p.x+b.x*d,p.y+b.y*d,p.z+b.z*d}))-h)/d;
  double m=ss(.42,.62,fbm(p,1.7,5)),q[3]={.92-.52*m+.16*(fbm(p,9,5)-.5),.5+g1*.8,.5+g2*.8};for(int k=0;k<3;k++){double c=q[k]*255;o[(k*Hh+y)*W+x]=c<0?0:c>255?255:c;}}
 FILE*f=fopen("mapa.raw","wb");fwrite(o,1,W*Hh*3,f);fclose(f);}
