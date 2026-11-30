/*
 * P2.8b image blit hot loops. Allocation-free; the Chemical caller validates
 * buffers/strides once and this helper re-clamps every source and destination
 * coordinate. RGBA8 straight source -> premultiplied destination compositing
 * matches the scalar image path.
 */
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <math.h>

static inline uint8_t ui_img_div255(uint32_t v) {
    uint32_t n = v + 128u;
    return (uint8_t)((n + (n >> 8u)) >> 8u);
}
static inline uint8_t ui_img_clamp8(uint32_t v) {
    return v > 255u ? 255u : (uint8_t)v;
}
static inline float ui_img_opacity(float v) {
    if (v != v || v < 0.0f) return 0.0f;
    if (v > 1.0f) return 1.0f;
    return v;
}
static inline uint8_t *ui_img_at(uint8_t *base, uint32_t stride, uint32_t x, uint32_t y) {
    return base + (size_t)y * stride + (size_t)x * 4u;
}
static inline void ui_img_sx(uint8_t *src, uint32_t stride, uint32_t ch,
                             float sx, float sy, uint32_t sw, uint32_t sh,
                             uint8_t *rr, uint8_t *gg, uint8_t *bb, uint8_t *aa) {
    int x = (int)floorf(sx);
    int y = (int)floorf(sy);
    if (x < 0) x = 0; if (x >= (int)sw) x = (int)sw - 1;
    if (y < 0) y = 0; if (y >= (int)sh) y = (int)sh - 1;
    uint8_t *p = src + (size_t)y * stride + (size_t)x * ch;
    if (ch == 4u) { *rr=p[0]; *gg=p[1]; *bb=p[2]; *aa=p[3]; }
    else if (ch == 3u) { *rr=p[0]; *gg=p[1]; *bb=p[2]; *aa=255; }
    else if (ch == 2u) { *rr=p[0]; *gg=p[0]; *bb=p[0]; *aa=p[1]; }
    else { *rr=p[0]; *gg=p[0]; *bb=p[0]; *aa=255; }
}
static inline void ui_img_blend(uint8_t *d, uint8_t r, uint8_t g, uint8_t b,
                                uint8_t a, float opacity) {
    uint32_t sa = a;
    sa = (sa * (uint32_t)(ui_img_opacity(opacity) * 255.0f)) / 255u;
    if (sa == 0u) return;
    uint32_t sr = ((uint32_t)r * sa) / 255u;
    uint32_t sg = ((uint32_t)g * sa) / 255u;
    uint32_t sb = ((uint32_t)b * sa) / 255u;
    uint32_t ia = 255u - sa;
    d[0] = ui_img_clamp8(sr + ui_img_div255((uint32_t)d[0] * ia));
    d[1] = ui_img_clamp8(sg + ui_img_div255((uint32_t)d[1] * ia));
    d[2] = ui_img_clamp8(sb + ui_img_div255((uint32_t)d[2] * ia));
    d[3] = ui_img_clamp8(sa + ui_img_div255((uint32_t)d[3] * ia));
}

static void ui_img_bilinear_generic(uint8_t *src, uint32_t stride, uint32_t ch,
                                    uint32_t sw, uint32_t sh, float sx, float sy,
                                    uint8_t *rr, uint8_t *gg, uint8_t *bb, uint8_t *aa) {
    int x0 = (int)floorf(sx - 0.5f);
    int y0 = (int)floorf(sy - 0.5f);
    float fx = sx - 0.5f - (float)x0;
    float fy = sy - 0.5f - (float)y0;
    uint8_t r00,g00,b00,a00,r10,g10,b10,a10,r01,g01,b01,a01,r11,g11,b11,a11;
    ui_img_sx(src,stride,ch,(float)x0,(float)y0,sw,sh,&r00,&g00,&b00,&a00);
    ui_img_sx(src,stride,ch,(float)(x0+1),(float)y0,sw,sh,&r10,&g10,&b10,&a10);
    ui_img_sx(src,stride,ch,(float)x0,(float)(y0+1),sw,sh,&r01,&g01,&b01,&a01);
    ui_img_sx(src,stride,ch,(float)(x0+1),(float)(y0+1),sw,sh,&r11,&g11,&b11,&a11);
    float fa00=(float)a00/255.0f, fa10=(float)a10/255.0f, fa01=(float)a01/255.0f, fa11=(float)a11/255.0f;
    float fa=fa00*(1.0f-fx)*(1.0f-fy)+fa10*fx*(1.0f-fy)+fa01*(1.0f-fx)*fy+fa11*fx*fy;
    if(fa<=0.0001f){*rr=0;*gg=0;*bb=0;*aa=0;return;}
    float fr=((float)r00*fa00)*(1.0f-fx)*(1.0f-fy)+((float)r10*fa10)*fx*(1.0f-fy)+((float)r01*fa01)*(1.0f-fx)*fy+((float)r11*fa11)*fx*fy;
    float fg=((float)g00*fa00)*(1.0f-fx)*(1.0f-fy)+((float)g10*fa10)*fx*(1.0f-fy)+((float)g01*fa01)*(1.0f-fx)*fy+((float)g11*fa11)*fx*fy;
    float fb=((float)b00*fa00)*(1.0f-fx)*(1.0f-fy)+((float)b10*fa10)*fx*(1.0f-fy)+((float)b01*fa01)*(1.0f-fx)*fy+((float)b11*fa11)*fx*fy;
    *rr=(uint8_t)(fr/fa); *gg=(uint8_t)(fg/fa); *bb=(uint8_t)(fb/fa); *aa=(uint8_t)(fa*255.0f);
}

int ui_image_blit_nearest(uint8_t *dst, uint32_t dw, uint32_t dh, uint32_t dstride,
                          uint8_t *src, uint32_t sw, uint32_t sh, uint32_t sstride,
                          uint32_t ch, uint8_t opaque,
                          float sx, float sy, float swidth, float sheight,
                          float dx, float dy, float dwidth, float dheight,
                          uint32_t x0, uint32_t y0, uint32_t x1, uint32_t y1,
                          float opacity) {
    if (dst == NULL || src == NULL || ch < 1u || ch > 4u || sw == 0u || sh == 0u ||
        dw == 0u || dh == 0u || dstride < dw * 4u || sstride < sw * ch) return 0;
    if (x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) return 0;
    float op=ui_img_opacity(opacity);
    if(op==0.0f) return 0;
    if (opaque && ch == 4u && sw == dw && sh == dh && sx == 0.0f && sy == 0.0f &&
        swidth == (float)sw && sheight == (float)sh && dx == 0.0f && dy == 0.0f &&
        dwidth == (float)dw && dheight == (float)dh && x0 == 0u && y0 == 0u && x1 == dw && y1 == dh && op == 1.0f) {
        uint32_t y=0u;
        for(;y<dh;y++) memcpy(dst+(size_t)y*dstride,src+(size_t)y*sstride,(size_t)dw*4u);
        return (int)(dw*dh);
    }
    uint32_t y=y0;
    int count=0;
    for(;y<y1;y++) {
        uint32_t x=x0;
        for(;x<x1;x++) {
            float u=((float)x+0.5f-dx)/dwidth;
            float v=((float)y+0.5f-dy)/dheight;
            float tx=sx+u*swidth, ty=sy+v*sheight;
            uint8_t r,g,b,a;
            ui_img_sx(src,sstride,ch,tx,ty,sw,sh,&r,&g,&b,&a);
            if(a>0) { ui_img_blend(ui_img_at(dst,dstride,x,y),r,g,b,a,op); count++; }
        }
    }
    return count;
}

int ui_image_blit_bilinear(uint8_t *dst, uint32_t dw, uint32_t dh, uint32_t dstride,
                           uint8_t *src, uint32_t sw, uint32_t sh, uint32_t sstride,
                           uint32_t ch, uint8_t opaque,
                           float sx, float sy, float swidth, float sheight,
                           float dx, float dy, float dwidth, float dheight,
                           uint32_t x0, uint32_t y0, uint32_t x1, uint32_t y1,
                           float opacity) {
    (void)opaque;
    if (dst == NULL || src == NULL || ch < 1u || ch > 4u || sw == 0u || sh == 0u ||
        dw == 0u || dh == 0u || dstride < dw * 4u || sstride < sw * ch) return 0;
    if (x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) return 0;
    float op=ui_img_opacity(opacity);
    if(op==0.0f) return 0;
    if(x1-x0 > 8192u) {
        uint32_t yy=y0;int cc=0;
        for(;yy<y1;yy++){uint32_t xx=x0;for(;xx<x1;xx++){float u=((float)xx+0.5f-dx)/dwidth;float v=((float)yy+0.5f-dy)/dheight;float tx=sx+u*swidth,ty=sy+v*sheight;uint8_t r,g,b,a;ui_img_bilinear_generic(src,sstride,ch,sw,sh,tx,ty,&r,&g,&b,&a);if(a>0){ui_img_blend(ui_img_at(dst,dstride,xx,yy),r,g,b,a,op);cc++;}}}return cc;
    }
    float xstep=swidth/dwidth;
    float ystep=sheight/dheight;
    int ix0a[8192];
    int ix1a[8192];
    int wxa[8192];
    uint32_t nx=x1-x0;
    float tx0=sx+((float)x0+0.5f-dx)*xstep;
    uint32_t xi=0u;float tx=tx0;
    for(;xi<nx;xi++,tx+=xstep){
        int q=(int)floorf(tx-0.5f);float ff=tx-0.5f-(float)q;int q1=q+1;
        if(q<0)q=0;if(q1<0)q1=0;if(q>=(int)sw)q=(int)sw-1;if(q1>=(int)sw)q1=(int)sw-1;
        ix0a[xi]=q;ix1a[xi]=q1;int w=(int)(ff*256.0f);if(w<0)w=0;if(w>256)w=256;wxa[xi]=w;
    }
    uint32_t y=y0;
    int count=0;
    for(;y<y1;y++) {
        float ty=sy+((float)y+0.5f-dy)*ystep;
        int iy0=(int)floorf(ty-0.5f);
        float fy=ty-0.5f-(float)iy0;
        int iy1=iy0+1;
        if(iy0<0)iy0=0; if(iy1<0)iy1=0;
        if(iy0>=(int)sh)iy0=(int)sh-1; if(iy1>=(int)sh)iy1=(int)sh-1;
        int wy=(int)(fy*256.0f);if(wy<0)wy=0;if(wy>256)wy=256;
        const uint8_t *r0=src+(size_t)iy0*sstride;
        const uint8_t *r1=src+(size_t)iy1*sstride;
        uint32_t x=x0;uint32_t j=0u;
        for(;x<x1;x++,j++) {
            int ix0=ix0a[j];int ix1=ix1a[j];int wx=wxa[j];
            int w00=(256-wx)*(256-wy),w10=wx*(256-wy),w01=(256-wx)*wy,w11=wx*wy;
            const uint8_t *p00=r0+(size_t)ix0*4u;
            const uint8_t *p10=r0+(size_t)ix1*4u;
            const uint8_t *p01=r1+(size_t)ix0*4u;
            const uint8_t *p11=r1+(size_t)ix1*4u;
            uint32_t a00=p00[3],a10=p10[3],a01=p01[3],a11=p11[3];
            if(opaque && op==1.0f && a00==255u && a10==255u && a01==255u && a11==255u){
                uint32_t sr=((uint32_t)p00[0]*(uint32_t)w00+(uint32_t)p10[0]*(uint32_t)w10+(uint32_t)p01[0]*(uint32_t)w01+(uint32_t)p11[0]*(uint32_t)w11+32768u)>>16u;
                uint32_t sg=((uint32_t)p00[1]*(uint32_t)w00+(uint32_t)p10[1]*(uint32_t)w10+(uint32_t)p01[1]*(uint32_t)w01+(uint32_t)p11[1]*(uint32_t)w11+32768u)>>16u;
                uint32_t sb=((uint32_t)p00[2]*(uint32_t)w00+(uint32_t)p10[2]*(uint32_t)w10+(uint32_t)p01[2]*(uint32_t)w01+(uint32_t)p11[2]*(uint32_t)w11+32768u)>>16u;
                uint8_t *d=ui_img_at(dst,dstride,x,y);d[0]=ui_img_clamp8(sr);d[1]=ui_img_clamp8(sg);d[2]=ui_img_clamp8(sb);d[3]=255u;count++;continue;
            }
            uint32_t sa=(a00*(uint32_t)w00+a10*(uint32_t)w10+a01*(uint32_t)w01+a11*(uint32_t)w11+32768u)>>16u;
            if(sa>0u){
                uint32_t sr=((uint32_t)p00[0]*a00*(uint32_t)w00+(uint32_t)p10[0]*a10*(uint32_t)w10+(uint32_t)p01[0]*a01*(uint32_t)w01+(uint32_t)p11[0]*a11*(uint32_t)w11+32768u)>>16u;
                uint32_t sg=((uint32_t)p00[1]*a00*(uint32_t)w00+(uint32_t)p10[1]*a10*(uint32_t)w10+(uint32_t)p01[1]*a01*(uint32_t)w01+(uint32_t)p11[1]*a11*(uint32_t)w11+32768u)>>16u;
                uint32_t sb=((uint32_t)p00[2]*a00*(uint32_t)w00+(uint32_t)p10[2]*a10*(uint32_t)w10+(uint32_t)p01[2]*a01*(uint32_t)w01+(uint32_t)p11[2]*a11*(uint32_t)w11+32768u)>>16u;
                uint32_t ia=(255u-sa)*(uint32_t)(op*255.0f)/255u;
                uint8_t *d=ui_img_at(dst,dstride,x,y);
                d[0]=ui_img_clamp8((sr*(uint32_t)(op*255.0f)/255u)+ui_img_div255((uint32_t)d[0]*ia));
                d[1]=ui_img_clamp8((sg*(uint32_t)(op*255.0f)/255u)+ui_img_div255((uint32_t)d[1]*ia));
                d[2]=ui_img_clamp8((sb*(uint32_t)(op*255.0f)/255u)+ui_img_div255((uint32_t)d[2]*ia));
                d[3]=ui_img_clamp8((sa*(uint32_t)(op*255.0f)/255u)+ui_img_div255((uint32_t)d[3]*ia));
                count++;
            }
        }
    }
    return count;
}

/* Two-stop opaque linear gradient fill for axis-aligned rects. The scalar
 * interpolation uses the same integer mix_u8 arithmetic as the Chemical path;
 * fully opaque stops can be stored directly. */
int ui_gradient_linear2(uint8_t *dst, uint32_t dw, uint32_t dh, uint32_t dstride,
                        uint32_t x0, uint32_t y0, uint32_t x1, uint32_t y1,
                        float sx, float sy, float ex, float ey,
                        uint8_t r0, uint8_t g0, uint8_t b0,
                        uint8_t r1, uint8_t g1, uint8_t b1, float opacity) {
    if (dst == NULL || dw == 0u || dh == 0u || dstride < dw * 4u) return 0;
    if (x0 >= x1 || y0 >= y1 || x1 > dw || y1 > dh) return 0;
    float op=ui_img_opacity(opacity);
    if(op==0.0f) return 0;
    float dx=ex-sx, dy=ey-sy; float dd=dx*dx+dy*dy;
    if(dd<=0.000001f) return 0;
    int count=0;
    uint32_t lut[256];
    for(uint32_t li=0u;li<256u;li++){
        uint32_t inv=255u-li;
        uint32_t lr=((uint32_t)r0*inv+(uint32_t)r1*li+127u)/255u;
        uint32_t lg=((uint32_t)g0*inv+(uint32_t)g1*li+127u)/255u;
        uint32_t lb=((uint32_t)b0*inv+(uint32_t)b1*li+127u)/255u;
        lut[li]=lr|(lg<<8u)|(lb<<16u)|(255u<<24u);
    }
    float invdd=1.0f/dd;float step=dx*invdd;
    for(uint32_t y=y0;y<y1;y++) {
        uint8_t *row=dst+(size_t)y*dstride;
        float t=(((float)x0+0.5f-sx)*dx+((float)y+0.5f-sy)*dy)*invdd;
        for(uint32_t x=x0;x<x1;x++,t+=step) {
            float tc=t; if(tc<0.0f)tc=0.0f; if(tc>1.0f)tc=1.0f;
            uint32_t ti=(uint32_t)(tc*255.0f); if(ti>255u)ti=255u;
            if(op==1.0f){uint32_t *d=(uint32_t *)(void *)(row+(size_t)x*4u);*d=lut[ti];}
            else {uint8_t rr=(uint8_t)(lut[ti]&255u);uint8_t gg=(uint8_t)((lut[ti]>>8u)&255u);uint8_t bb=(uint8_t)((lut[ti]>>16u)&255u);ui_img_blend(row+(size_t)x*4u,rr,gg,bb,255u,op);}
            count++;
        }
    }
    return count;
}
