# Writes the MPFR references of a maths harness for scripts/audit/arb_check.py:
# the oracle's values at n generated inputs and, with seed 1, the corpus.
# Doubles are written as their bits, so nothing is lost in between.
# Usage: Rscript scripts/audit/dump_references.R <bessel|special_functions|distributions> <n> <seed>
a<-commandArgs(TRUE); h<-a[1]; set.seed(as.integer(a[3])); library(oracle); source("harnesses/lib/maths.R")
g<-new.env(); sys.source(paste0("harnesses/",h,".gen.R"),envir=g)
f<-list.files(file.path("corpus",h),full.names=TRUE)
IN<-c(if(a[3]=="1") lapply(f,function(p) readBin(p,"raw",1e4)), g$generate(as.integer(a[2])))
X<-function(v) vapply(v,function(z) paste(rev(writeBin(as.double(z),raw(),endian="little")),collapse=""),"")
out<-function(src,...,ref) if(length(ref)==1&&!is.na(ref)) cat(src,...,X(ref),sep="\t",fill=FALSE,"\n")
for(b in IN){ k<-as.integer(b[1])
 if(h=="bessel"){kd<-bessel_kinds[k%%6+1];v<-maths_doubles(b,2,2);if(!all(is.finite(v))||v[1]<=0||abs(v[2])>1000) next
  sc<-grepl("scaled",kd);out(h,substr(kd,1,1),paste(X(v),collapse=","),sc,FALSE,ref=mp_bessel(substr(kd,1,1),v[1],v[2],sc)[1])}
 if(h=="special_functions"){fn<-special_fns[k%%length(special_fns)+1];v<-maths_doubles(b,2,2);if(!is.finite(v[1])) next
  out(h,fn,paste(X(v),collapse=","),FALSE,FALSE,ref=mp_special(fn,v[1],v[2])[1])}
 if(h=="distributions"){d<-names(dist_specs)[k%%length(dist_specs)+1];sp<-dist_specs[[d]];v<-maths_doubles(b,2,4);x<-v[1];p<-v[2:(1+sp$n)]
  if(!isTRUE(sp$regular(p))||!is.finite(x)) next; s<-sp$support(p); if(isTRUE(sp$discrete)){if(x<s[1]||x>s[2]||x!=round(x)) next} else if(x<=s[1]||x>=s[2]) next
  A<-paste(X(c(x,p)),collapse=",")
  for(lg in c(FALSE,TRUE)){out("d",d,A,FALSE,lg,ref=mp_dist(d,"d",x,p,TRUE,lg)[1]); for(lo in c(TRUE,FALSE)) out("p",d,A,lo,lg,ref=mp_dist(d,"p",x,p,lo,lg)[1])}}
}
