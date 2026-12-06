; ModuleID = 'vecadd-host.bc'
source_filename = "/home/build-local/independent-gpgpu/benchmarks/level1/vecadd/vecadd.cu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.dim3 = type { i32, i32, i32 }

$_ZN4dim3C2Ejjj = comdat any

@.str = private unnamed_addr constant [6 x i8] c"n:b:h\00", align 1, !dbg !0
@optarg = external global ptr, align 8
@stderr = external global ptr, align 8
@.str.1 = private unnamed_addr constant [46 x i8] c"Error: numElements and blockSize must be > 0\0A\00", align 1, !dbg !8
@.str.2 = private unnamed_addr constant [49 x i8] c"[Vector addition of %d elements] (blockSize=%d)\0A\00", align 1, !dbg !13
@.str.3 = private unnamed_addr constant [34 x i8] c"Failed to allocate host vectors!\0A\00", align 1, !dbg !18
@.str.4 = private unnamed_addr constant [41 x i8] c"Failed to allocate device vector A (%s)\0A\00", align 1, !dbg !23
@.str.5 = private unnamed_addr constant [41 x i8] c"Failed to allocate device vector B (%s)\0A\00", align 1, !dbg !28
@.str.6 = private unnamed_addr constant [41 x i8] c"Failed to allocate device vector C (%s)\0A\00", align 1, !dbg !30
@.str.7 = private unnamed_addr constant [37 x i8] c"Copy input data from host to device\0A\00", align 1, !dbg !32
@.str.8 = private unnamed_addr constant [18 x i8] c"H2D A failed: %s\0A\00", align 1, !dbg !37
@.str.9 = private unnamed_addr constant [18 x i8] c"H2D B failed: %s\0A\00", align 1, !dbg !42
@.str.10 = private unnamed_addr constant [49 x i8] c"CUDA kernel launch with %d blocks of %d threads\0A\00", align 1, !dbg !44
@.str.11 = private unnamed_addr constant [26 x i8] c"Kernel launch failed: %s\0A\00", align 1, !dbg !46
@.str.12 = private unnamed_addr constant [34 x i8] c"cudaDeviceSynchronize failed: %s\0A\00", align 1, !dbg !51
@.str.13 = private unnamed_addr constant [38 x i8] c"Copy output data from device to host\0A\00", align 1, !dbg !53
@.str.14 = private unnamed_addr constant [18 x i8] c"D2H C failed: %s\0A\00", align 1, !dbg !58
@.str.15 = private unnamed_addr constant [43 x i8] c"Result verification failed at element %d!\0A\00", align 1, !dbg !60
@.str.16 = private unnamed_addr constant [13 x i8] c"Test PASSED\0A\00", align 1, !dbg !65
@.str.17 = private unnamed_addr constant [6 x i8] c"Done\0A\00", align 1, !dbg !70
@.str.18 = private unnamed_addr constant [138 x i8] c"Usage: %s [-n numElements] [-b blockSize] [-h]\0A  -n  vector length (default 16)\0A  -b  threads per block (default 4)\0A  -h  show this help\0A\00", align 1, !dbg !72
@0 = private unnamed_addr constant [19 x i8] c"vectorAddPKfS0_Pfi\00", align 1

; Function Attrs: mustprogress noinline norecurse optnone uwtable
define dso_local void @_Z24__device_stub__vectorAddPKfS0_Pfi(ptr noundef %0, ptr noundef %1, ptr noundef %2, i32 noundef %3) #0 !dbg !1136 {
  %5 = alloca ptr, align 8
  %6 = alloca ptr, align 8
  %7 = alloca ptr, align 8
  %8 = alloca i32, align 4
  %9 = alloca %struct.dim3, align 8
  %10 = alloca %struct.dim3, align 8
  %11 = alloca i64, align 8
  %12 = alloca ptr, align 8
  %13 = alloca { i64, i32 }, align 8
  %14 = alloca { i64, i32 }, align 8
  store ptr %0, ptr %5, align 8
    #dbg_declare(ptr %5, !1142, !DIExpression(), !1143)
  store ptr %1, ptr %6, align 8
    #dbg_declare(ptr %6, !1144, !DIExpression(), !1145)
  store ptr %2, ptr %7, align 8
    #dbg_declare(ptr %7, !1146, !DIExpression(), !1147)
  store i32 %3, ptr %8, align 4
    #dbg_declare(ptr %8, !1148, !DIExpression(), !1149)
  %15 = alloca ptr, i64 4, align 16, !dbg !1150
  %16 = getelementptr ptr, ptr %15, i32 0, !dbg !1150
  store ptr %5, ptr %16, align 8, !dbg !1150
  %17 = getelementptr ptr, ptr %15, i32 1, !dbg !1150
  store ptr %6, ptr %17, align 8, !dbg !1150
  %18 = getelementptr ptr, ptr %15, i32 2, !dbg !1150
  store ptr %7, ptr %18, align 8, !dbg !1150
  %19 = getelementptr ptr, ptr %15, i32 3, !dbg !1150
  store ptr %8, ptr %19, align 8, !dbg !1150
  %20 = call i32 @__cudaPopCallConfiguration(ptr %9, ptr %10, ptr %11, ptr %12), !dbg !1150
  %21 = load i64, ptr %11, align 8, !dbg !1150
  %22 = load ptr, ptr %12, align 8, !dbg !1150
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %13, ptr align 8 %9, i64 12, i1 false), !dbg !1150
  %23 = getelementptr inbounds nuw { i64, i32 }, ptr %13, i32 0, i32 0, !dbg !1150
  %24 = load i64, ptr %23, align 8, !dbg !1150
  %25 = getelementptr inbounds nuw { i64, i32 }, ptr %13, i32 0, i32 1, !dbg !1150
  %26 = load i32, ptr %25, align 8, !dbg !1150
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %14, ptr align 8 %10, i64 12, i1 false), !dbg !1150
  %27 = getelementptr inbounds nuw { i64, i32 }, ptr %14, i32 0, i32 0, !dbg !1150
  %28 = load i64, ptr %27, align 8, !dbg !1150
  %29 = getelementptr inbounds nuw { i64, i32 }, ptr %14, i32 0, i32 1, !dbg !1150
  %30 = load i32, ptr %29, align 8, !dbg !1150
  %31 = bitcast i32 4 to i32
  %32 = call i32 @cudaLaunchKernel_vortex(ptr @0, i64 %24, i32 %26, i64 %28, i32 %30, ptr %15, i64 %21, ptr %22, i32 %31), !dbg !1150
  br label %33, !dbg !1150

33:                                               ; preds = %4
  ret void, !dbg !1151
}

declare i32 @__cudaPopCallConfiguration(ptr, ptr, ptr, ptr)

declare i32 @cudaLaunchKernel(ptr, i64, i32, i64, i32, ptr, i64, ptr)

; Function Attrs: nocallback nofree nounwind willreturn memory(argmem: readwrite)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias nocapture writeonly, ptr noalias nocapture readonly, i64, i1 immarg) #1

; Function Attrs: mustprogress noinline norecurse optnone uwtable
define dso_local noundef i32 @main(i32 noundef %0, ptr noundef %1) #2 !dbg !1152 {
  %3 = alloca i32, align 4
  %4 = alloca i32, align 4
  %5 = alloca ptr, align 8
  %6 = alloca i32, align 4
  %7 = alloca i32, align 4
  %8 = alloca i32, align 4
  %9 = alloca i64, align 8
  %10 = alloca ptr, align 8
  %11 = alloca ptr, align 8
  %12 = alloca ptr, align 8
  %13 = alloca i32, align 4
  %14 = alloca ptr, align 8
  %15 = alloca ptr, align 8
  %16 = alloca ptr, align 8
  %17 = alloca i32, align 4
  %18 = alloca i32, align 4
  %19 = alloca %struct.dim3, align 4
  %20 = alloca %struct.dim3, align 4
  %21 = alloca { i64, i32 }, align 4
  %22 = alloca { i64, i32 }, align 4
  %23 = alloca i32, align 4
  store i32 0, ptr %3, align 4
  store i32 %0, ptr %4, align 4
    #dbg_declare(ptr %4, !1155, !DIExpression(), !1156)
  store ptr %1, ptr %5, align 8
    #dbg_declare(ptr %5, !1157, !DIExpression(), !1158)
    #dbg_declare(ptr %6, !1159, !DIExpression(), !1160)
  store i32 16, ptr %6, align 4, !dbg !1160
    #dbg_declare(ptr %7, !1161, !DIExpression(), !1162)
  store i32 4, ptr %7, align 4, !dbg !1162
    #dbg_declare(ptr %8, !1163, !DIExpression(), !1164)
  br label %24, !dbg !1165

24:                                               ; preds = %45, %2
  %25 = load i32, ptr %4, align 4, !dbg !1166
  %26 = load ptr, ptr %5, align 8, !dbg !1167
  %27 = call i32 @getopt(i32 noundef %25, ptr noundef %26, ptr noundef @.str) #10, !dbg !1168
  store i32 %27, ptr %8, align 4, !dbg !1169
  %28 = icmp ne i32 %27, -1, !dbg !1170
  br i1 %28, label %29, label %46, !dbg !1165

29:                                               ; preds = %24
  %30 = load i32, ptr %8, align 4, !dbg !1171
  switch i32 %30, label %41 [
    i32 110, label %31
    i32 98, label %34
    i32 104, label %37
  ], !dbg !1173

31:                                               ; preds = %29
  %32 = load ptr, ptr @optarg, align 8, !dbg !1174
  %33 = call i32 @atoi(ptr noundef %32) #11, !dbg !1176
  store i32 %33, ptr %6, align 4, !dbg !1177
  br label %45, !dbg !1178

34:                                               ; preds = %29
  %35 = load ptr, ptr @optarg, align 8, !dbg !1179
  %36 = call i32 @atoi(ptr noundef %35) #11, !dbg !1180
  store i32 %36, ptr %7, align 4, !dbg !1181
  br label %45, !dbg !1182

37:                                               ; preds = %29
  %38 = load ptr, ptr %5, align 8, !dbg !1183
  %39 = getelementptr inbounds ptr, ptr %38, i64 0, !dbg !1183
  %40 = load ptr, ptr %39, align 8, !dbg !1183
  call void @_ZL5usagePKc(ptr noundef %40), !dbg !1184
  store i32 0, ptr %3, align 4, !dbg !1185
  br label %261, !dbg !1185

41:                                               ; preds = %29
  %42 = load ptr, ptr %5, align 8, !dbg !1186
  %43 = getelementptr inbounds ptr, ptr %42, i64 0, !dbg !1186
  %44 = load ptr, ptr %43, align 8, !dbg !1186
  call void @_ZL5usagePKc(ptr noundef %44), !dbg !1187
  store i32 1, ptr %3, align 4, !dbg !1188
  br label %261, !dbg !1188

45:                                               ; preds = %34, %31
  br label %24, !dbg !1165, !llvm.loop !1189

46:                                               ; preds = %24
  %47 = load i32, ptr %6, align 4, !dbg !1192
  %48 = icmp sle i32 %47, 0, !dbg !1194
  br i1 %48, label %52, label %49, !dbg !1195

49:                                               ; preds = %46
  %50 = load i32, ptr %7, align 4, !dbg !1196
  %51 = icmp sle i32 %50, 0, !dbg !1197
  br i1 %51, label %52, label %55, !dbg !1195

52:                                               ; preds = %49, %46
  %53 = load ptr, ptr @stderr, align 8, !dbg !1198
  %54 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %53, ptr noundef @.str.1) #10, !dbg !1200
  store i32 1, ptr %3, align 4, !dbg !1201
  br label %261, !dbg !1201

55:                                               ; preds = %49
  %56 = load i32, ptr %6, align 4, !dbg !1202
  %57 = load i32, ptr %7, align 4, !dbg !1203
  %58 = call i32 (ptr, ...) @printf(ptr noundef @.str.2, i32 noundef %56, i32 noundef %57), !dbg !1204
    #dbg_declare(ptr %9, !1205, !DIExpression(), !1206)
  %59 = load i32, ptr %6, align 4, !dbg !1207
  %60 = sext i32 %59 to i64, !dbg !1207
  %61 = mul i64 %60, 4, !dbg !1208
  store i64 %61, ptr %9, align 8, !dbg !1206
    #dbg_declare(ptr %10, !1209, !DIExpression(), !1210)
  %62 = load i64, ptr %9, align 8, !dbg !1211
  %63 = call noalias ptr @malloc(i64 noundef %62) #12, !dbg !1212
  store ptr %63, ptr %10, align 8, !dbg !1210
    #dbg_declare(ptr %11, !1213, !DIExpression(), !1214)
  %64 = load i64, ptr %9, align 8, !dbg !1215
  %65 = call noalias ptr @malloc(i64 noundef %64) #12, !dbg !1216
  store ptr %65, ptr %11, align 8, !dbg !1214
    #dbg_declare(ptr %12, !1217, !DIExpression(), !1218)
  %66 = load i64, ptr %9, align 8, !dbg !1219
  %67 = call noalias ptr @malloc(i64 noundef %66) #12, !dbg !1220
  store ptr %67, ptr %12, align 8, !dbg !1218
  %68 = load ptr, ptr %10, align 8, !dbg !1221
  %69 = icmp ne ptr %68, null, !dbg !1221
  br i1 %69, label %70, label %76, !dbg !1223

70:                                               ; preds = %55
  %71 = load ptr, ptr %11, align 8, !dbg !1224
  %72 = icmp ne ptr %71, null, !dbg !1224
  br i1 %72, label %73, label %76, !dbg !1225

73:                                               ; preds = %70
  %74 = load ptr, ptr %12, align 8, !dbg !1226
  %75 = icmp ne ptr %74, null, !dbg !1226
  br i1 %75, label %79, label %76, !dbg !1225

76:                                               ; preds = %73, %70, %55
  %77 = load ptr, ptr @stderr, align 8, !dbg !1227
  %78 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %77, ptr noundef @.str.3) #10, !dbg !1229
  store i32 1, ptr %3, align 4, !dbg !1230
  br label %261, !dbg !1230

79:                                               ; preds = %73
    #dbg_declare(ptr %13, !1231, !DIExpression(), !1233)
  store i32 0, ptr %13, align 4, !dbg !1233
  br label %80, !dbg !1234

80:                                               ; preds = %99, %79
  %81 = load i32, ptr %13, align 4, !dbg !1235
  %82 = load i32, ptr %6, align 4, !dbg !1237
  %83 = icmp slt i32 %81, %82, !dbg !1238
  br i1 %83, label %84, label %102, !dbg !1239

84:                                               ; preds = %80
  %85 = call i32 @rand() #10, !dbg !1240
  %86 = sitofp i32 %85 to float, !dbg !1240
  %87 = fdiv float %86, 0x41E0000000000000, !dbg !1242
  %88 = load ptr, ptr %10, align 8, !dbg !1243
  %89 = load i32, ptr %13, align 4, !dbg !1244
  %90 = sext i32 %89 to i64, !dbg !1243
  %91 = getelementptr inbounds float, ptr %88, i64 %90, !dbg !1243
  store float %87, ptr %91, align 4, !dbg !1245
  %92 = call i32 @rand() #10, !dbg !1246
  %93 = sitofp i32 %92 to float, !dbg !1246
  %94 = fdiv float %93, 0x41E0000000000000, !dbg !1247
  %95 = load ptr, ptr %11, align 8, !dbg !1248
  %96 = load i32, ptr %13, align 4, !dbg !1249
  %97 = sext i32 %96 to i64, !dbg !1248
  %98 = getelementptr inbounds float, ptr %95, i64 %97, !dbg !1248
  store float %94, ptr %98, align 4, !dbg !1250
  br label %99, !dbg !1251

99:                                               ; preds = %84
  %100 = load i32, ptr %13, align 4, !dbg !1252
  %101 = add nsw i32 %100, 1, !dbg !1252
  store i32 %101, ptr %13, align 4, !dbg !1252
  br label %80, !dbg !1253, !llvm.loop !1254

102:                                              ; preds = %80
    #dbg_declare(ptr %14, !1256, !DIExpression(), !1257)
  store ptr null, ptr %14, align 8, !dbg !1257
    #dbg_declare(ptr %15, !1258, !DIExpression(), !1259)
  store ptr null, ptr %15, align 8, !dbg !1259
    #dbg_declare(ptr %16, !1260, !DIExpression(), !1261)
  store ptr null, ptr %16, align 8, !dbg !1261
    #dbg_declare(ptr %17, !1262, !DIExpression(), !1264)
  %103 = load i64, ptr %9, align 8, !dbg !1265
  %104 = call i32 @cudaMalloc(ptr noundef %14, i64 noundef %103), !dbg !1266
  store i32 %104, ptr %17, align 4, !dbg !1267
  %105 = load i32, ptr %17, align 4, !dbg !1268
  %106 = icmp ne i32 %105, 0, !dbg !1270
  br i1 %106, label %107, label %112, !dbg !1270

107:                                              ; preds = %102
  %108 = load ptr, ptr @stderr, align 8, !dbg !1271
  %109 = load i32, ptr %17, align 4, !dbg !1273
  %110 = call ptr @cudaGetErrorString(i32 noundef %109), !dbg !1274
  %111 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %108, ptr noundef @.str.4, ptr noundef %110) #10, !dbg !1275
  store i32 1, ptr %3, align 4, !dbg !1276
  br label %261, !dbg !1276

112:                                              ; preds = %102
  %113 = load i64, ptr %9, align 8, !dbg !1277
  %114 = call i32 @cudaMalloc(ptr noundef %15, i64 noundef %113), !dbg !1278
  store i32 %114, ptr %17, align 4, !dbg !1279
  %115 = load i32, ptr %17, align 4, !dbg !1280
  %116 = icmp ne i32 %115, 0, !dbg !1282
  br i1 %116, label %117, label %122, !dbg !1282

117:                                              ; preds = %112
  %118 = load ptr, ptr @stderr, align 8, !dbg !1283
  %119 = load i32, ptr %17, align 4, !dbg !1285
  %120 = call ptr @cudaGetErrorString(i32 noundef %119), !dbg !1286
  %121 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %118, ptr noundef @.str.5, ptr noundef %120) #10, !dbg !1287
  store i32 1, ptr %3, align 4, !dbg !1288
  br label %261, !dbg !1288

122:                                              ; preds = %112
  %123 = load i64, ptr %9, align 8, !dbg !1289
  %124 = call i32 @cudaMalloc(ptr noundef %16, i64 noundef %123), !dbg !1290
  store i32 %124, ptr %17, align 4, !dbg !1291
  %125 = load i32, ptr %17, align 4, !dbg !1292
  %126 = icmp ne i32 %125, 0, !dbg !1294
  br i1 %126, label %127, label %132, !dbg !1294

127:                                              ; preds = %122
  %128 = load ptr, ptr @stderr, align 8, !dbg !1295
  %129 = load i32, ptr %17, align 4, !dbg !1297
  %130 = call ptr @cudaGetErrorString(i32 noundef %129), !dbg !1298
  %131 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %128, ptr noundef @.str.6, ptr noundef %130) #10, !dbg !1299
  store i32 1, ptr %3, align 4, !dbg !1300
  br label %261, !dbg !1300

132:                                              ; preds = %122
  %133 = call i32 (ptr, ...) @printf(ptr noundef @.str.7), !dbg !1301
  %134 = load ptr, ptr %14, align 8, !dbg !1302
  %135 = load ptr, ptr %10, align 8, !dbg !1303
  %136 = load i64, ptr %9, align 8, !dbg !1304
  %137 = call i32 @cudaMemcpy(ptr noundef %134, ptr noundef %135, i64 noundef %136, i32 noundef 1), !dbg !1305
  store i32 %137, ptr %17, align 4, !dbg !1306
  %138 = load i32, ptr %17, align 4, !dbg !1307
  %139 = icmp ne i32 %138, 0, !dbg !1309
  br i1 %139, label %140, label %145, !dbg !1309

140:                                              ; preds = %132
  %141 = load ptr, ptr @stderr, align 8, !dbg !1310
  %142 = load i32, ptr %17, align 4, !dbg !1312
  %143 = call ptr @cudaGetErrorString(i32 noundef %142), !dbg !1313
  %144 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %141, ptr noundef @.str.8, ptr noundef %143) #10, !dbg !1314
  store i32 1, ptr %3, align 4, !dbg !1315
  br label %261, !dbg !1315

145:                                              ; preds = %132
  %146 = load ptr, ptr %15, align 8, !dbg !1316
  %147 = load ptr, ptr %11, align 8, !dbg !1317
  %148 = load i64, ptr %9, align 8, !dbg !1318
  %149 = call i32 @cudaMemcpy(ptr noundef %146, ptr noundef %147, i64 noundef %148, i32 noundef 1), !dbg !1319
  store i32 %149, ptr %17, align 4, !dbg !1320
  %150 = load i32, ptr %17, align 4, !dbg !1321
  %151 = icmp ne i32 %150, 0, !dbg !1323
  br i1 %151, label %152, label %157, !dbg !1323

152:                                              ; preds = %145
  %153 = load ptr, ptr @stderr, align 8, !dbg !1324
  %154 = load i32, ptr %17, align 4, !dbg !1326
  %155 = call ptr @cudaGetErrorString(i32 noundef %154), !dbg !1327
  %156 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %153, ptr noundef @.str.9, ptr noundef %155) #10, !dbg !1328
  store i32 1, ptr %3, align 4, !dbg !1329
  br label %261, !dbg !1329

157:                                              ; preds = %145
    #dbg_declare(ptr %18, !1330, !DIExpression(), !1331)
  %158 = load i32, ptr %6, align 4, !dbg !1332
  %159 = load i32, ptr %7, align 4, !dbg !1333
  %160 = add nsw i32 %158, %159, !dbg !1334
  %161 = sub nsw i32 %160, 1, !dbg !1335
  %162 = load i32, ptr %7, align 4, !dbg !1336
  %163 = sdiv i32 %161, %162, !dbg !1337
  store i32 %163, ptr %18, align 4, !dbg !1331
  %164 = load i32, ptr %18, align 4, !dbg !1338
  %165 = load i32, ptr %7, align 4, !dbg !1339
  %166 = call i32 (ptr, ...) @printf(ptr noundef @.str.10, i32 noundef %164, i32 noundef %165), !dbg !1340
  %167 = load i32, ptr %18, align 4, !dbg !1341
  call void @_ZN4dim3C2Ejjj(ptr noundef nonnull align 4 dereferenceable(12) %19, i32 noundef %167, i32 noundef 1, i32 noundef 1), !dbg !1341
  %168 = load i32, ptr %7, align 4, !dbg !1342
  call void @_ZN4dim3C2Ejjj(ptr noundef nonnull align 4 dereferenceable(12) %20, i32 noundef %168, i32 noundef 1, i32 noundef 1), !dbg !1342
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %21, ptr align 4 %19, i64 12, i1 false), !dbg !1343
  %169 = getelementptr inbounds nuw { i64, i32 }, ptr %21, i32 0, i32 0, !dbg !1343
  %170 = load i64, ptr %169, align 4, !dbg !1343
  %171 = getelementptr inbounds nuw { i64, i32 }, ptr %21, i32 0, i32 1, !dbg !1343
  %172 = load i32, ptr %171, align 4, !dbg !1343
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %22, ptr align 4 %20, i64 12, i1 false), !dbg !1343
  %173 = getelementptr inbounds nuw { i64, i32 }, ptr %22, i32 0, i32 0, !dbg !1343
  %174 = load i64, ptr %173, align 4, !dbg !1343
  %175 = getelementptr inbounds nuw { i64, i32 }, ptr %22, i32 0, i32 1, !dbg !1343
  %176 = load i32, ptr %175, align 4, !dbg !1343
  %177 = call i32 @__cudaPushCallConfiguration(i64 %170, i32 %172, i64 %174, i32 %176, i64 noundef 0, ptr noundef null), !dbg !1343
  %178 = icmp ne i32 %177, 0, !dbg !1343
  br i1 %178, label %185, label %179, !dbg !1344

179:                                              ; preds = %157
  %180 = load ptr, ptr %14, align 8, !dbg !1345
  %181 = load ptr, ptr %15, align 8, !dbg !1346
  %182 = load ptr, ptr %16, align 8, !dbg !1347
  %183 = load i32, ptr %6, align 4, !dbg !1348
  call void @_Z24__device_stub__vectorAddPKfS0_Pfi(ptr noundef %180, ptr noundef %181, ptr noundef %182, i32 noundef %183) #13, !dbg !1344
  %184 = call i32 @cudaDeviceSynchronize(), !dbg !1344
  br label %185, !dbg !1344

185:                                              ; preds = %179, %157
  %186 = call i32 @cudaGetLastError(), !dbg !1349
  store i32 %186, ptr %17, align 4, !dbg !1350
  %187 = load i32, ptr %17, align 4, !dbg !1351
  %188 = icmp ne i32 %187, 0, !dbg !1353
  br i1 %188, label %189, label %194, !dbg !1353

189:                                              ; preds = %185
  %190 = load ptr, ptr @stderr, align 8, !dbg !1354
  %191 = load i32, ptr %17, align 4, !dbg !1356
  %192 = call ptr @cudaGetErrorString(i32 noundef %191), !dbg !1357
  %193 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %190, ptr noundef @.str.11, ptr noundef %192) #10, !dbg !1358
  store i32 1, ptr %3, align 4, !dbg !1359
  br label %261, !dbg !1359

194:                                              ; preds = %185
  %195 = call i32 @cudaDeviceSynchronize(), !dbg !1360
  store i32 %195, ptr %17, align 4, !dbg !1361
  %196 = load i32, ptr %17, align 4, !dbg !1362
  %197 = icmp ne i32 %196, 0, !dbg !1364
  br i1 %197, label %198, label %203, !dbg !1364

198:                                              ; preds = %194
  %199 = load ptr, ptr @stderr, align 8, !dbg !1365
  %200 = load i32, ptr %17, align 4, !dbg !1367
  %201 = call ptr @cudaGetErrorString(i32 noundef %200), !dbg !1368
  %202 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %199, ptr noundef @.str.12, ptr noundef %201) #10, !dbg !1369
  store i32 1, ptr %3, align 4, !dbg !1370
  br label %261, !dbg !1370

203:                                              ; preds = %194
  %204 = call i32 (ptr, ...) @printf(ptr noundef @.str.13), !dbg !1371
  %205 = load ptr, ptr %12, align 8, !dbg !1372
  %206 = load ptr, ptr %16, align 8, !dbg !1373
  %207 = load i64, ptr %9, align 8, !dbg !1374
  %208 = call i32 @cudaMemcpy(ptr noundef %205, ptr noundef %206, i64 noundef %207, i32 noundef 2), !dbg !1375
  store i32 %208, ptr %17, align 4, !dbg !1376
  %209 = load i32, ptr %17, align 4, !dbg !1377
  %210 = icmp ne i32 %209, 0, !dbg !1379
  br i1 %210, label %211, label %216, !dbg !1379

211:                                              ; preds = %203
  %212 = load ptr, ptr @stderr, align 8, !dbg !1380
  %213 = load i32, ptr %17, align 4, !dbg !1382
  %214 = call ptr @cudaGetErrorString(i32 noundef %213), !dbg !1383
  %215 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %212, ptr noundef @.str.14, ptr noundef %214) #10, !dbg !1384
  store i32 1, ptr %3, align 4, !dbg !1385
  br label %261, !dbg !1385

216:                                              ; preds = %203
    #dbg_declare(ptr %23, !1386, !DIExpression(), !1388)
  store i32 0, ptr %23, align 4, !dbg !1388
  br label %217, !dbg !1389

217:                                              ; preds = %246, %216
  %218 = load i32, ptr %23, align 4, !dbg !1390
  %219 = load i32, ptr %6, align 4, !dbg !1392
  %220 = icmp slt i32 %218, %219, !dbg !1393
  br i1 %220, label %221, label %249, !dbg !1394

221:                                              ; preds = %217
  %222 = load ptr, ptr %10, align 8, !dbg !1395
  %223 = load i32, ptr %23, align 4, !dbg !1398
  %224 = sext i32 %223 to i64, !dbg !1395
  %225 = getelementptr inbounds float, ptr %222, i64 %224, !dbg !1395
  %226 = load float, ptr %225, align 4, !dbg !1395
  %227 = load ptr, ptr %11, align 8, !dbg !1399
  %228 = load i32, ptr %23, align 4, !dbg !1400
  %229 = sext i32 %228 to i64, !dbg !1399
  %230 = getelementptr inbounds float, ptr %227, i64 %229, !dbg !1399
  %231 = load float, ptr %230, align 4, !dbg !1399
  %232 = fadd float %226, %231, !dbg !1401
  %233 = load ptr, ptr %12, align 8, !dbg !1402
  %234 = load i32, ptr %23, align 4, !dbg !1403
  %235 = sext i32 %234 to i64, !dbg !1402
  %236 = getelementptr inbounds float, ptr %233, i64 %235, !dbg !1402
  %237 = load float, ptr %236, align 4, !dbg !1402
  %238 = fsub float %232, %237, !dbg !1404
  %239 = call float @llvm.fabs.f32(float %238), !dbg !1405
  %240 = fcmp ogt float %239, 0x3EE4F8B580000000, !dbg !1406
  br i1 %240, label %241, label %245, !dbg !1406

241:                                              ; preds = %221
  %242 = load ptr, ptr @stderr, align 8, !dbg !1407
  %243 = load i32, ptr %23, align 4, !dbg !1409
  %244 = call i32 (ptr, ptr, ...) @fprintf(ptr noundef %242, ptr noundef @.str.15, i32 noundef %243) #10, !dbg !1410
  store i32 1, ptr %3, align 4, !dbg !1411
  br label %261, !dbg !1411

245:                                              ; preds = %221
  br label %246, !dbg !1412

246:                                              ; preds = %245
  %247 = load i32, ptr %23, align 4, !dbg !1413
  %248 = add nsw i32 %247, 1, !dbg !1413
  store i32 %248, ptr %23, align 4, !dbg !1413
  br label %217, !dbg !1414, !llvm.loop !1415

249:                                              ; preds = %217
  %250 = call i32 (ptr, ...) @printf(ptr noundef @.str.16), !dbg !1417
  %251 = load ptr, ptr %14, align 8, !dbg !1418
  %252 = call i32 @cudaFree(ptr noundef %251), !dbg !1419
  %253 = load ptr, ptr %15, align 8, !dbg !1420
  %254 = call i32 @cudaFree(ptr noundef %253), !dbg !1421
  %255 = load ptr, ptr %16, align 8, !dbg !1422
  %256 = call i32 @cudaFree(ptr noundef %255), !dbg !1423
  %257 = load ptr, ptr %10, align 8, !dbg !1424
  call void @free(ptr noundef %257) #10, !dbg !1425
  %258 = load ptr, ptr %11, align 8, !dbg !1426
  call void @free(ptr noundef %258) #10, !dbg !1427
  %259 = load ptr, ptr %12, align 8, !dbg !1428
  call void @free(ptr noundef %259) #10, !dbg !1429
  %260 = call i32 (ptr, ...) @printf(ptr noundef @.str.17), !dbg !1430
  store i32 0, ptr %3, align 4, !dbg !1431
  br label %261, !dbg !1431

261:                                              ; preds = %249, %241, %211, %198, %189, %152, %140, %127, %117, %107, %76, %52, %41, %37
  %262 = load i32, ptr %3, align 4, !dbg !1432
  ret i32 %262, !dbg !1432
}

; Function Attrs: nounwind
declare i32 @getopt(i32 noundef, ptr noundef, ptr noundef) #3

; Function Attrs: nounwind willreturn memory(read)
declare i32 @atoi(ptr noundef) #4

; Function Attrs: mustprogress noinline optnone uwtable
define internal void @_ZL5usagePKc(ptr noundef %0) #5 !dbg !1433 {
  %2 = alloca ptr, align 8
  store ptr %0, ptr %2, align 8
    #dbg_declare(ptr %2, !1436, !DIExpression(), !1437)
  %3 = load ptr, ptr %2, align 8, !dbg !1438
  %4 = call i32 (ptr, ...) @printf(ptr noundef @.str.18, ptr noundef %3), !dbg !1439
  ret void, !dbg !1440
}

; Function Attrs: nounwind
declare i32 @fprintf(ptr noundef, ptr noundef, ...) #3

declare i32 @printf(ptr noundef, ...) #6

; Function Attrs: nounwind allocsize(0)
declare noalias ptr @malloc(i64 noundef) #7

; Function Attrs: nounwind
declare i32 @rand() #3

declare i32 @cudaMalloc(ptr noundef, i64 noundef) #6

declare ptr @cudaGetErrorString(i32 noundef) #6

declare i32 @cudaMemcpy(ptr noundef, ptr noundef, i64 noundef, i32 noundef) #6

declare i32 @__cudaPushCallConfiguration(i64, i32, i64, i32, i64 noundef, ptr noundef) #6

; Function Attrs: mustprogress noinline nounwind optnone uwtable
define linkonce_odr dso_local void @_ZN4dim3C2Ejjj(ptr noundef nonnull align 4 dereferenceable(12) %0, i32 noundef %1, i32 noundef %2, i32 noundef %3) unnamed_addr #8 comdat align 2 !dbg !1441 {
  %5 = alloca ptr, align 8
  %6 = alloca i32, align 4
  %7 = alloca i32, align 4
  %8 = alloca i32, align 4
  store ptr %0, ptr %5, align 8
    #dbg_declare(ptr %5, !1442, !DIExpression(), !1444)
  store i32 %1, ptr %6, align 4
    #dbg_declare(ptr %6, !1445, !DIExpression(), !1446)
  store i32 %2, ptr %7, align 4
    #dbg_declare(ptr %7, !1447, !DIExpression(), !1448)
  store i32 %3, ptr %8, align 4
    #dbg_declare(ptr %8, !1449, !DIExpression(), !1450)
  %9 = load ptr, ptr %5, align 8
  %10 = getelementptr inbounds nuw %struct.dim3, ptr %9, i32 0, i32 0, !dbg !1451
  %11 = load i32, ptr %6, align 4, !dbg !1452
  store i32 %11, ptr %10, align 4, !dbg !1451
  %12 = getelementptr inbounds nuw %struct.dim3, ptr %9, i32 0, i32 1, !dbg !1453
  %13 = load i32, ptr %7, align 4, !dbg !1454
  store i32 %13, ptr %12, align 4, !dbg !1453
  %14 = getelementptr inbounds nuw %struct.dim3, ptr %9, i32 0, i32 2, !dbg !1455
  %15 = load i32, ptr %8, align 4, !dbg !1456
  store i32 %15, ptr %14, align 4, !dbg !1455
  ret void, !dbg !1457
}

declare i32 @cudaGetLastError() #6

declare i32 @cudaDeviceSynchronize() #6

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare float @llvm.fabs.f32(float) #9

declare i32 @cudaFree(ptr noundef) #6

; Function Attrs: nounwind
declare void @free(ptr noundef) #3

declare i32 @cudaLaunchKernel_vortex(ptr, i64, i32, i64, i32, ptr, i64, ptr, i32)

attributes #0 = { mustprogress noinline norecurse optnone uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" "uniform-work-group-size"="true" }
attributes #1 = { nocallback nofree nounwind willreturn memory(argmem: readwrite) }
attributes #2 = { mustprogress noinline norecurse optnone uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #3 = { nounwind "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #4 = { nounwind willreturn memory(read) "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #5 = { mustprogress noinline optnone uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #6 = { "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #7 = { nounwind allocsize(0) "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #8 = { mustprogress noinline nounwind optnone uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #9 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #10 = { nounwind }
attributes #11 = { nounwind willreturn memory(read) }
attributes #12 = { nounwind allocsize(0) }
attributes #13 = { "uniform-work-group-size"="true" }

!llvm.module.flags = !{!77, !78, !79, !80, !81, !82, !83, !84}
!llvm.dbg.cu = !{!85}
!llvm.ident = !{!1135}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(scope: null, file: !2, line: 40, type: !3, isLocal: true, isDefinition: true)
!2 = !DIFile(filename: "vecadd.cu", directory: "/home/build-local/independent-gpgpu/benchmarks/level1/vecadd", checksumkind: CSK_MD5, checksum: "46bb7ee9c32481984a1ceb8bfe563c6c")
!3 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 48, elements: !6)
!4 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !5)
!5 = !DIBasicType(name: "char", size: 8, encoding: DW_ATE_signed_char)
!6 = !{!7}
!7 = !DISubrange(count: 6)
!8 = !DIGlobalVariableExpression(var: !9, expr: !DIExpression())
!9 = distinct !DIGlobalVariable(scope: null, file: !2, line: 49, type: !10, isLocal: true, isDefinition: true)
!10 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 368, elements: !11)
!11 = !{!12}
!12 = !DISubrange(count: 46)
!13 = !DIGlobalVariableExpression(var: !14, expr: !DIExpression())
!14 = distinct !DIGlobalVariable(scope: null, file: !2, line: 53, type: !15, isLocal: true, isDefinition: true)
!15 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 392, elements: !16)
!16 = !{!17}
!17 = !DISubrange(count: 49)
!18 = !DIGlobalVariableExpression(var: !19, expr: !DIExpression())
!19 = distinct !DIGlobalVariable(scope: null, file: !2, line: 63, type: !20, isLocal: true, isDefinition: true)
!20 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 272, elements: !21)
!21 = !{!22}
!22 = !DISubrange(count: 34)
!23 = !DIGlobalVariableExpression(var: !24, expr: !DIExpression())
!24 = distinct !DIGlobalVariable(scope: null, file: !2, line: 79, type: !25, isLocal: true, isDefinition: true)
!25 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 328, elements: !26)
!26 = !{!27}
!27 = !DISubrange(count: 41)
!28 = !DIGlobalVariableExpression(var: !29, expr: !DIExpression())
!29 = distinct !DIGlobalVariable(scope: null, file: !2, line: 85, type: !25, isLocal: true, isDefinition: true)
!30 = !DIGlobalVariableExpression(var: !31, expr: !DIExpression())
!31 = distinct !DIGlobalVariable(scope: null, file: !2, line: 91, type: !25, isLocal: true, isDefinition: true)
!32 = !DIGlobalVariableExpression(var: !33, expr: !DIExpression())
!33 = distinct !DIGlobalVariable(scope: null, file: !2, line: 97, type: !34, isLocal: true, isDefinition: true)
!34 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 296, elements: !35)
!35 = !{!36}
!36 = !DISubrange(count: 37)
!37 = !DIGlobalVariableExpression(var: !38, expr: !DIExpression())
!38 = distinct !DIGlobalVariable(scope: null, file: !2, line: 100, type: !39, isLocal: true, isDefinition: true)
!39 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 144, elements: !40)
!40 = !{!41}
!41 = !DISubrange(count: 18)
!42 = !DIGlobalVariableExpression(var: !43, expr: !DIExpression())
!43 = distinct !DIGlobalVariable(scope: null, file: !2, line: 105, type: !39, isLocal: true, isDefinition: true)
!44 = !DIGlobalVariableExpression(var: !45, expr: !DIExpression())
!45 = distinct !DIGlobalVariable(scope: null, file: !2, line: 111, type: !15, isLocal: true, isDefinition: true)
!46 = !DIGlobalVariableExpression(var: !47, expr: !DIExpression())
!47 = distinct !DIGlobalVariable(scope: null, file: !2, line: 117, type: !48, isLocal: true, isDefinition: true)
!48 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 208, elements: !49)
!49 = !{!50}
!50 = !DISubrange(count: 26)
!51 = !DIGlobalVariableExpression(var: !52, expr: !DIExpression())
!52 = distinct !DIGlobalVariable(scope: null, file: !2, line: 122, type: !20, isLocal: true, isDefinition: true)
!53 = !DIGlobalVariableExpression(var: !54, expr: !DIExpression())
!54 = distinct !DIGlobalVariable(scope: null, file: !2, line: 128, type: !55, isLocal: true, isDefinition: true)
!55 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 304, elements: !56)
!56 = !{!57}
!57 = !DISubrange(count: 38)
!58 = !DIGlobalVariableExpression(var: !59, expr: !DIExpression())
!59 = distinct !DIGlobalVariable(scope: null, file: !2, line: 131, type: !39, isLocal: true, isDefinition: true)
!60 = !DIGlobalVariableExpression(var: !61, expr: !DIExpression())
!61 = distinct !DIGlobalVariable(scope: null, file: !2, line: 138, type: !62, isLocal: true, isDefinition: true)
!62 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 344, elements: !63)
!63 = !{!64}
!64 = !DISubrange(count: 43)
!65 = !DIGlobalVariableExpression(var: !66, expr: !DIExpression())
!66 = distinct !DIGlobalVariable(scope: null, file: !2, line: 142, type: !67, isLocal: true, isDefinition: true)
!67 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 104, elements: !68)
!68 = !{!69}
!69 = !DISubrange(count: 13)
!70 = !DIGlobalVariableExpression(var: !71, expr: !DIExpression())
!71 = distinct !DIGlobalVariable(scope: null, file: !2, line: 151, type: !3, isLocal: true, isDefinition: true)
!72 = !DIGlobalVariableExpression(var: !73, expr: !DIExpression())
!73 = distinct !DIGlobalVariable(scope: null, file: !2, line: 28, type: !74, isLocal: true, isDefinition: true)
!74 = !DICompositeType(tag: DW_TAG_array_type, baseType: !4, size: 1104, elements: !75)
!75 = !{!76}
!76 = !DISubrange(count: 138)
!77 = !{i32 2, !"SDK Version", [2 x i32] [i32 12, i32 1]}
!78 = !{i32 7, !"Dwarf Version", i32 5}
!79 = !{i32 2, !"Debug Info Version", i32 3}
!80 = !{i32 1, !"wchar_size", i32 4}
!81 = !{i32 8, !"PIC Level", i32 2}
!82 = !{i32 7, !"PIE Level", i32 2}
!83 = !{i32 7, !"uwtable", i32 2}
!84 = !{i32 7, !"frame-pointer", i32 2}
!85 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_11, file: !86, producer: "clang version 20.1.8 (https://github.com/vortexgpgpu/llvm.git a0df07abbec2fd58d9f38ffc9902d2a97da8c6f6)", isOptimized: false, runtimeVersion: 0, emissionKind: FullDebug, enums: !87, retainedTypes: !251, globals: !290, imports: !291, splitDebugInlining: false, nameTableKind: None)
!86 = !DIFile(filename: "/home/build-local/independent-gpgpu/benchmarks/level1/vecadd/vecadd.cu", directory: "/home/build-local/independent-gpgpu/benchmarks/level1/vecadd", checksumkind: CSK_MD5, checksum: "46bb7ee9c32481984a1ceb8bfe563c6c")
!87 = !{!88, !112, !244}
!88 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "sm_selector", scope: !90, file: !89, line: 88, baseType: !93, size: 64, flags: DIFlagEnumClass, elements: !95, identifier: "_ZTSN2nv6target6detail11sm_selectorE")
!89 = !DIFile(filename: "tools/cuda-12.1/include/nv/target", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "52a5d9f208f0bee379aef0f845e435ed")
!90 = !DINamespace(name: "detail", scope: !91)
!91 = !DINamespace(name: "target", scope: !92)
!92 = !DINamespace(name: "nv", scope: null)
!93 = !DIDerivedType(tag: DW_TAG_typedef, name: "base_int_t", scope: !90, file: !89, line: 50, baseType: !94)
!94 = !DIBasicType(name: "unsigned long long", size: 64, encoding: DW_ATE_unsigned)
!95 = !{!96, !97, !98, !99, !100, !101, !102, !103, !104, !105, !106, !107, !108, !109, !110, !111}
!96 = !DIEnumerator(name: "sm_35", value: 35, isUnsigned: true)
!97 = !DIEnumerator(name: "sm_37", value: 37, isUnsigned: true)
!98 = !DIEnumerator(name: "sm_50", value: 50, isUnsigned: true)
!99 = !DIEnumerator(name: "sm_52", value: 52, isUnsigned: true)
!100 = !DIEnumerator(name: "sm_53", value: 53, isUnsigned: true)
!101 = !DIEnumerator(name: "sm_60", value: 60, isUnsigned: true)
!102 = !DIEnumerator(name: "sm_61", value: 61, isUnsigned: true)
!103 = !DIEnumerator(name: "sm_62", value: 62, isUnsigned: true)
!104 = !DIEnumerator(name: "sm_70", value: 70, isUnsigned: true)
!105 = !DIEnumerator(name: "sm_72", value: 72, isUnsigned: true)
!106 = !DIEnumerator(name: "sm_75", value: 75, isUnsigned: true)
!107 = !DIEnumerator(name: "sm_80", value: 80, isUnsigned: true)
!108 = !DIEnumerator(name: "sm_86", value: 86, isUnsigned: true)
!109 = !DIEnumerator(name: "sm_87", value: 87, isUnsigned: true)
!110 = !DIEnumerator(name: "sm_89", value: 89, isUnsigned: true)
!111 = !DIEnumerator(name: "sm_90", value: 90, isUnsigned: true)
!112 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "cudaError", file: !113, line: 203, baseType: !114, size: 32, elements: !115, identifier: "_ZTS9cudaError")
!113 = !DIFile(filename: "tools/cuda-12.1/include/driver_types.h", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "25aab038c55aa05da081a33bde4b771e")
!114 = !DIBasicType(name: "unsigned int", size: 32, encoding: DW_ATE_unsigned)
!115 = !{!116, !117, !118, !119, !120, !121, !122, !123, !124, !125, !126, !127, !128, !129, !130, !131, !132, !133, !134, !135, !136, !137, !138, !139, !140, !141, !142, !143, !144, !145, !146, !147, !148, !149, !150, !151, !152, !153, !154, !155, !156, !157, !158, !159, !160, !161, !162, !163, !164, !165, !166, !167, !168, !169, !170, !171, !172, !173, !174, !175, !176, !177, !178, !179, !180, !181, !182, !183, !184, !185, !186, !187, !188, !189, !190, !191, !192, !193, !194, !195, !196, !197, !198, !199, !200, !201, !202, !203, !204, !205, !206, !207, !208, !209, !210, !211, !212, !213, !214, !215, !216, !217, !218, !219, !220, !221, !222, !223, !224, !225, !226, !227, !228, !229, !230, !231, !232, !233, !234, !235, !236, !237, !238, !239, !240, !241, !242, !243}
!116 = !DIEnumerator(name: "cudaSuccess", value: 0, isUnsigned: true)
!117 = !DIEnumerator(name: "cudaErrorInvalidValue", value: 1, isUnsigned: true)
!118 = !DIEnumerator(name: "cudaErrorMemoryAllocation", value: 2, isUnsigned: true)
!119 = !DIEnumerator(name: "cudaErrorInitializationError", value: 3, isUnsigned: true)
!120 = !DIEnumerator(name: "cudaErrorCudartUnloading", value: 4, isUnsigned: true)
!121 = !DIEnumerator(name: "cudaErrorProfilerDisabled", value: 5, isUnsigned: true)
!122 = !DIEnumerator(name: "cudaErrorProfilerNotInitialized", value: 6, isUnsigned: true)
!123 = !DIEnumerator(name: "cudaErrorProfilerAlreadyStarted", value: 7, isUnsigned: true)
!124 = !DIEnumerator(name: "cudaErrorProfilerAlreadyStopped", value: 8, isUnsigned: true)
!125 = !DIEnumerator(name: "cudaErrorInvalidConfiguration", value: 9, isUnsigned: true)
!126 = !DIEnumerator(name: "cudaErrorInvalidPitchValue", value: 12, isUnsigned: true)
!127 = !DIEnumerator(name: "cudaErrorInvalidSymbol", value: 13, isUnsigned: true)
!128 = !DIEnumerator(name: "cudaErrorInvalidHostPointer", value: 16, isUnsigned: true)
!129 = !DIEnumerator(name: "cudaErrorInvalidDevicePointer", value: 17, isUnsigned: true)
!130 = !DIEnumerator(name: "cudaErrorInvalidTexture", value: 18, isUnsigned: true)
!131 = !DIEnumerator(name: "cudaErrorInvalidTextureBinding", value: 19, isUnsigned: true)
!132 = !DIEnumerator(name: "cudaErrorInvalidChannelDescriptor", value: 20, isUnsigned: true)
!133 = !DIEnumerator(name: "cudaErrorInvalidMemcpyDirection", value: 21, isUnsigned: true)
!134 = !DIEnumerator(name: "cudaErrorAddressOfConstant", value: 22, isUnsigned: true)
!135 = !DIEnumerator(name: "cudaErrorTextureFetchFailed", value: 23, isUnsigned: true)
!136 = !DIEnumerator(name: "cudaErrorTextureNotBound", value: 24, isUnsigned: true)
!137 = !DIEnumerator(name: "cudaErrorSynchronizationError", value: 25, isUnsigned: true)
!138 = !DIEnumerator(name: "cudaErrorInvalidFilterSetting", value: 26, isUnsigned: true)
!139 = !DIEnumerator(name: "cudaErrorInvalidNormSetting", value: 27, isUnsigned: true)
!140 = !DIEnumerator(name: "cudaErrorMixedDeviceExecution", value: 28, isUnsigned: true)
!141 = !DIEnumerator(name: "cudaErrorNotYetImplemented", value: 31, isUnsigned: true)
!142 = !DIEnumerator(name: "cudaErrorMemoryValueTooLarge", value: 32, isUnsigned: true)
!143 = !DIEnumerator(name: "cudaErrorStubLibrary", value: 34, isUnsigned: true)
!144 = !DIEnumerator(name: "cudaErrorInsufficientDriver", value: 35, isUnsigned: true)
!145 = !DIEnumerator(name: "cudaErrorCallRequiresNewerDriver", value: 36, isUnsigned: true)
!146 = !DIEnumerator(name: "cudaErrorInvalidSurface", value: 37, isUnsigned: true)
!147 = !DIEnumerator(name: "cudaErrorDuplicateVariableName", value: 43, isUnsigned: true)
!148 = !DIEnumerator(name: "cudaErrorDuplicateTextureName", value: 44, isUnsigned: true)
!149 = !DIEnumerator(name: "cudaErrorDuplicateSurfaceName", value: 45, isUnsigned: true)
!150 = !DIEnumerator(name: "cudaErrorDevicesUnavailable", value: 46, isUnsigned: true)
!151 = !DIEnumerator(name: "cudaErrorIncompatibleDriverContext", value: 49, isUnsigned: true)
!152 = !DIEnumerator(name: "cudaErrorMissingConfiguration", value: 52, isUnsigned: true)
!153 = !DIEnumerator(name: "cudaErrorPriorLaunchFailure", value: 53, isUnsigned: true)
!154 = !DIEnumerator(name: "cudaErrorLaunchMaxDepthExceeded", value: 65, isUnsigned: true)
!155 = !DIEnumerator(name: "cudaErrorLaunchFileScopedTex", value: 66, isUnsigned: true)
!156 = !DIEnumerator(name: "cudaErrorLaunchFileScopedSurf", value: 67, isUnsigned: true)
!157 = !DIEnumerator(name: "cudaErrorSyncDepthExceeded", value: 68, isUnsigned: true)
!158 = !DIEnumerator(name: "cudaErrorLaunchPendingCountExceeded", value: 69, isUnsigned: true)
!159 = !DIEnumerator(name: "cudaErrorInvalidDeviceFunction", value: 98, isUnsigned: true)
!160 = !DIEnumerator(name: "cudaErrorNoDevice", value: 100, isUnsigned: true)
!161 = !DIEnumerator(name: "cudaErrorInvalidDevice", value: 101, isUnsigned: true)
!162 = !DIEnumerator(name: "cudaErrorDeviceNotLicensed", value: 102, isUnsigned: true)
!163 = !DIEnumerator(name: "cudaErrorSoftwareValidityNotEstablished", value: 103, isUnsigned: true)
!164 = !DIEnumerator(name: "cudaErrorStartupFailure", value: 127, isUnsigned: true)
!165 = !DIEnumerator(name: "cudaErrorInvalidKernelImage", value: 200, isUnsigned: true)
!166 = !DIEnumerator(name: "cudaErrorDeviceUninitialized", value: 201, isUnsigned: true)
!167 = !DIEnumerator(name: "cudaErrorMapBufferObjectFailed", value: 205, isUnsigned: true)
!168 = !DIEnumerator(name: "cudaErrorUnmapBufferObjectFailed", value: 206, isUnsigned: true)
!169 = !DIEnumerator(name: "cudaErrorArrayIsMapped", value: 207, isUnsigned: true)
!170 = !DIEnumerator(name: "cudaErrorAlreadyMapped", value: 208, isUnsigned: true)
!171 = !DIEnumerator(name: "cudaErrorNoKernelImageForDevice", value: 209, isUnsigned: true)
!172 = !DIEnumerator(name: "cudaErrorAlreadyAcquired", value: 210, isUnsigned: true)
!173 = !DIEnumerator(name: "cudaErrorNotMapped", value: 211, isUnsigned: true)
!174 = !DIEnumerator(name: "cudaErrorNotMappedAsArray", value: 212, isUnsigned: true)
!175 = !DIEnumerator(name: "cudaErrorNotMappedAsPointer", value: 213, isUnsigned: true)
!176 = !DIEnumerator(name: "cudaErrorECCUncorrectable", value: 214, isUnsigned: true)
!177 = !DIEnumerator(name: "cudaErrorUnsupportedLimit", value: 215, isUnsigned: true)
!178 = !DIEnumerator(name: "cudaErrorDeviceAlreadyInUse", value: 216, isUnsigned: true)
!179 = !DIEnumerator(name: "cudaErrorPeerAccessUnsupported", value: 217, isUnsigned: true)
!180 = !DIEnumerator(name: "cudaErrorInvalidPtx", value: 218, isUnsigned: true)
!181 = !DIEnumerator(name: "cudaErrorInvalidGraphicsContext", value: 219, isUnsigned: true)
!182 = !DIEnumerator(name: "cudaErrorNvlinkUncorrectable", value: 220, isUnsigned: true)
!183 = !DIEnumerator(name: "cudaErrorJitCompilerNotFound", value: 221, isUnsigned: true)
!184 = !DIEnumerator(name: "cudaErrorUnsupportedPtxVersion", value: 222, isUnsigned: true)
!185 = !DIEnumerator(name: "cudaErrorJitCompilationDisabled", value: 223, isUnsigned: true)
!186 = !DIEnumerator(name: "cudaErrorUnsupportedExecAffinity", value: 224, isUnsigned: true)
!187 = !DIEnumerator(name: "cudaErrorUnsupportedDevSideSync", value: 225, isUnsigned: true)
!188 = !DIEnumerator(name: "cudaErrorInvalidSource", value: 300, isUnsigned: true)
!189 = !DIEnumerator(name: "cudaErrorFileNotFound", value: 301, isUnsigned: true)
!190 = !DIEnumerator(name: "cudaErrorSharedObjectSymbolNotFound", value: 302, isUnsigned: true)
!191 = !DIEnumerator(name: "cudaErrorSharedObjectInitFailed", value: 303, isUnsigned: true)
!192 = !DIEnumerator(name: "cudaErrorOperatingSystem", value: 304, isUnsigned: true)
!193 = !DIEnumerator(name: "cudaErrorInvalidResourceHandle", value: 400, isUnsigned: true)
!194 = !DIEnumerator(name: "cudaErrorIllegalState", value: 401, isUnsigned: true)
!195 = !DIEnumerator(name: "cudaErrorSymbolNotFound", value: 500, isUnsigned: true)
!196 = !DIEnumerator(name: "cudaErrorNotReady", value: 600, isUnsigned: true)
!197 = !DIEnumerator(name: "cudaErrorIllegalAddress", value: 700, isUnsigned: true)
!198 = !DIEnumerator(name: "cudaErrorLaunchOutOfResources", value: 701, isUnsigned: true)
!199 = !DIEnumerator(name: "cudaErrorLaunchTimeout", value: 702, isUnsigned: true)
!200 = !DIEnumerator(name: "cudaErrorLaunchIncompatibleTexturing", value: 703, isUnsigned: true)
!201 = !DIEnumerator(name: "cudaErrorPeerAccessAlreadyEnabled", value: 704, isUnsigned: true)
!202 = !DIEnumerator(name: "cudaErrorPeerAccessNotEnabled", value: 705, isUnsigned: true)
!203 = !DIEnumerator(name: "cudaErrorSetOnActiveProcess", value: 708, isUnsigned: true)
!204 = !DIEnumerator(name: "cudaErrorContextIsDestroyed", value: 709, isUnsigned: true)
!205 = !DIEnumerator(name: "cudaErrorAssert", value: 710, isUnsigned: true)
!206 = !DIEnumerator(name: "cudaErrorTooManyPeers", value: 711, isUnsigned: true)
!207 = !DIEnumerator(name: "cudaErrorHostMemoryAlreadyRegistered", value: 712, isUnsigned: true)
!208 = !DIEnumerator(name: "cudaErrorHostMemoryNotRegistered", value: 713, isUnsigned: true)
!209 = !DIEnumerator(name: "cudaErrorHardwareStackError", value: 714, isUnsigned: true)
!210 = !DIEnumerator(name: "cudaErrorIllegalInstruction", value: 715, isUnsigned: true)
!211 = !DIEnumerator(name: "cudaErrorMisalignedAddress", value: 716, isUnsigned: true)
!212 = !DIEnumerator(name: "cudaErrorInvalidAddressSpace", value: 717, isUnsigned: true)
!213 = !DIEnumerator(name: "cudaErrorInvalidPc", value: 718, isUnsigned: true)
!214 = !DIEnumerator(name: "cudaErrorLaunchFailure", value: 719, isUnsigned: true)
!215 = !DIEnumerator(name: "cudaErrorCooperativeLaunchTooLarge", value: 720, isUnsigned: true)
!216 = !DIEnumerator(name: "cudaErrorNotPermitted", value: 800, isUnsigned: true)
!217 = !DIEnumerator(name: "cudaErrorNotSupported", value: 801, isUnsigned: true)
!218 = !DIEnumerator(name: "cudaErrorSystemNotReady", value: 802, isUnsigned: true)
!219 = !DIEnumerator(name: "cudaErrorSystemDriverMismatch", value: 803, isUnsigned: true)
!220 = !DIEnumerator(name: "cudaErrorCompatNotSupportedOnDevice", value: 804, isUnsigned: true)
!221 = !DIEnumerator(name: "cudaErrorMpsConnectionFailed", value: 805, isUnsigned: true)
!222 = !DIEnumerator(name: "cudaErrorMpsRpcFailure", value: 806, isUnsigned: true)
!223 = !DIEnumerator(name: "cudaErrorMpsServerNotReady", value: 807, isUnsigned: true)
!224 = !DIEnumerator(name: "cudaErrorMpsMaxClientsReached", value: 808, isUnsigned: true)
!225 = !DIEnumerator(name: "cudaErrorMpsMaxConnectionsReached", value: 809, isUnsigned: true)
!226 = !DIEnumerator(name: "cudaErrorMpsClientTerminated", value: 810, isUnsigned: true)
!227 = !DIEnumerator(name: "cudaErrorCdpNotSupported", value: 811, isUnsigned: true)
!228 = !DIEnumerator(name: "cudaErrorCdpVersionMismatch", value: 812, isUnsigned: true)
!229 = !DIEnumerator(name: "cudaErrorStreamCaptureUnsupported", value: 900, isUnsigned: true)
!230 = !DIEnumerator(name: "cudaErrorStreamCaptureInvalidated", value: 901, isUnsigned: true)
!231 = !DIEnumerator(name: "cudaErrorStreamCaptureMerge", value: 902, isUnsigned: true)
!232 = !DIEnumerator(name: "cudaErrorStreamCaptureUnmatched", value: 903, isUnsigned: true)
!233 = !DIEnumerator(name: "cudaErrorStreamCaptureUnjoined", value: 904, isUnsigned: true)
!234 = !DIEnumerator(name: "cudaErrorStreamCaptureIsolation", value: 905, isUnsigned: true)
!235 = !DIEnumerator(name: "cudaErrorStreamCaptureImplicit", value: 906, isUnsigned: true)
!236 = !DIEnumerator(name: "cudaErrorCapturedEvent", value: 907, isUnsigned: true)
!237 = !DIEnumerator(name: "cudaErrorStreamCaptureWrongThread", value: 908, isUnsigned: true)
!238 = !DIEnumerator(name: "cudaErrorTimeout", value: 909, isUnsigned: true)
!239 = !DIEnumerator(name: "cudaErrorGraphExecUpdateFailure", value: 910, isUnsigned: true)
!240 = !DIEnumerator(name: "cudaErrorExternalDevice", value: 911, isUnsigned: true)
!241 = !DIEnumerator(name: "cudaErrorInvalidClusterSize", value: 912, isUnsigned: true)
!242 = !DIEnumerator(name: "cudaErrorUnknown", value: 999, isUnsigned: true)
!243 = !DIEnumerator(name: "cudaErrorApiFailureBase", value: 10000, isUnsigned: true)
!244 = !DICompositeType(tag: DW_TAG_enumeration_type, name: "cudaMemcpyKind", file: !113, line: 1214, baseType: !114, size: 32, elements: !245, identifier: "_ZTS14cudaMemcpyKind")
!245 = !{!246, !247, !248, !249, !250}
!246 = !DIEnumerator(name: "cudaMemcpyHostToHost", value: 0, isUnsigned: true)
!247 = !DIEnumerator(name: "cudaMemcpyHostToDevice", value: 1, isUnsigned: true)
!248 = !DIEnumerator(name: "cudaMemcpyDeviceToHost", value: 2, isUnsigned: true)
!249 = !DIEnumerator(name: "cudaMemcpyDeviceToDevice", value: 3, isUnsigned: true)
!250 = !DIEnumerator(name: "cudaMemcpyDefault", value: 4, isUnsigned: true)
!251 = !{!252, !255, !256, !257, !259, !266}
!252 = !DIDerivedType(tag: DW_TAG_typedef, name: "size_t", file: !253, line: 18, baseType: !254)
!253 = !DIFile(filename: "tools/llvm-vortex/lib/clang/20/include/__stddef_size_t.h", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "2c44e821a2b1951cde2eb0fb2e656867")
!254 = !DIBasicType(name: "unsigned long", size: 64, encoding: DW_ATE_unsigned)
!255 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !256, size: 64)
!256 = !DIBasicType(name: "float", size: 32, encoding: DW_ATE_float)
!257 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !258, size: 64)
!258 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: null, size: 64)
!259 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "target_description", scope: !90, file: !89, line: 81, size: 64, flags: DIFlagTypePassByValue | DIFlagNonTrivial, elements: !260, identifier: "_ZTSN2nv6target6detail18target_descriptionE")
!260 = !{!261, !262}
!261 = !DIDerivedType(tag: DW_TAG_member, name: "targets", scope: !259, file: !89, line: 82, baseType: !93, size: 64)
!262 = !DISubprogram(name: "target_description", scope: !259, file: !89, line: 84, type: !263, scopeLine: 84, flags: DIFlagPrototyped, spFlags: 0)
!263 = !DISubroutineType(types: !264)
!264 = !{null, !265, !93}
!265 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !259, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!266 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "dim3", file: !267, line: 418, size: 96, flags: DIFlagTypePassByValue | DIFlagNonTrivial, elements: !268, identifier: "_ZTS4dim3")
!267 = !DIFile(filename: "tools/cuda-12.1/include/vector_types.h", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "2a5001670f9fc21ea8b1379a76f36a08")
!268 = !{!269, !270, !271, !272, !276, !285}
!269 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !266, file: !267, line: 420, baseType: !114, size: 32)
!270 = !DIDerivedType(tag: DW_TAG_member, name: "y", scope: !266, file: !267, line: 420, baseType: !114, size: 32, offset: 32)
!271 = !DIDerivedType(tag: DW_TAG_member, name: "z", scope: !266, file: !267, line: 420, baseType: !114, size: 32, offset: 64)
!272 = !DISubprogram(name: "dim3", scope: !266, file: !267, line: 423, type: !273, scopeLine: 423, flags: DIFlagPrototyped, spFlags: 0)
!273 = !DISubroutineType(types: !274)
!274 = !{null, !275, !114, !114, !114}
!275 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !266, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!276 = !DISubprogram(name: "dim3", scope: !266, file: !267, line: 424, type: !277, scopeLine: 424, flags: DIFlagPrototyped, spFlags: 0)
!277 = !DISubroutineType(types: !278)
!278 = !{null, !275, !279}
!279 = !DIDerivedType(tag: DW_TAG_typedef, name: "uint3", file: !267, line: 384, baseType: !280)
!280 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "uint3", file: !267, line: 192, size: 96, flags: DIFlagTypePassByValue, elements: !281, identifier: "_ZTS5uint3")
!281 = !{!282, !283, !284}
!282 = !DIDerivedType(tag: DW_TAG_member, name: "x", scope: !280, file: !267, line: 194, baseType: !114, size: 32)
!283 = !DIDerivedType(tag: DW_TAG_member, name: "y", scope: !280, file: !267, line: 194, baseType: !114, size: 32, offset: 32)
!284 = !DIDerivedType(tag: DW_TAG_member, name: "z", scope: !280, file: !267, line: 194, baseType: !114, size: 32, offset: 64)
!285 = !DISubprogram(name: "operator uint3", linkageName: "_ZNK4dim3cv5uint3Ev", scope: !266, file: !267, line: 425, type: !286, scopeLine: 425, flags: DIFlagPrototyped, spFlags: 0)
!286 = !DISubroutineType(types: !287)
!287 = !{!279, !288}
!288 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !289, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!289 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !266)
!290 = !{!0, !8, !13, !18, !23, !28, !30, !32, !37, !42, !44, !46, !51, !53, !58, !60, !65, !70, !72}
!291 = !{!292, !299, !303, !305, !307, !309, !311, !315, !317, !319, !321, !323, !325, !327, !329, !331, !333, !335, !337, !339, !341, !343, !347, !349, !351, !353, !357, !362, !364, !366, !371, !375, !377, !379, !381, !383, !385, !387, !389, !391, !396, !400, !402, !407, !411, !413, !415, !417, !419, !421, !425, !427, !429, !433, !439, !443, !445, !447, !449, !451, !455, !457, !459, !463, !465, !467, !469, !471, !473, !475, !477, !479, !481, !485, !491, !493, !495, !499, !501, !503, !505, !507, !509, !511, !513, !517, !521, !523, !525, !530, !532, !534, !536, !538, !540, !542, !545, !547, !549, !551, !556, !558, !560, !562, !564, !566, !568, !570, !572, !574, !576, !578, !582, !584, !586, !588, !590, !592, !594, !596, !598, !600, !602, !604, !606, !608, !610, !612, !616, !618, !622, !624, !626, !628, !630, !632, !634, !636, !638, !640, !644, !646, !650, !652, !654, !656, !660, !662, !666, !668, !670, !672, !674, !676, !678, !680, !682, !684, !686, !688, !690, !694, !696, !700, !702, !704, !706, !708, !710, !714, !716, !718, !720, !722, !724, !726, !730, !734, !736, !738, !740, !742, !746, !748, !752, !754, !756, !758, !760, !762, !764, !768, !770, !774, !776, !778, !782, !784, !786, !788, !790, !792, !794, !798, !804, !808, !813, !815, !817, !821, !825, !835, !839, !843, !847, !851, !856, !858, !862, !866, !870, !878, !882, !886, !888, !892, !896, !900, !906, !910, !914, !916, !924, !928, !935, !937, !939, !943, !947, !951, !955, !959, !963, !964, !965, !966, !968, !969, !970, !971, !972, !973, !974, !976, !977, !978, !979, !980, !981, !982, !984, !985, !986, !987, !988, !989, !990, !991, !992, !993, !994, !995, !996, !997, !998, !999, !1000, !1001, !1002, !1003, !1004, !1005, !1006, !1007, !1008, !1012, !1014, !1016, !1018, !1020, !1022, !1024, !1026, !1028, !1030, !1032, !1034, !1036, !1038, !1040, !1042, !1044, !1046, !1048, !1050, !1052, !1054, !1056, !1058, !1060, !1062, !1064, !1066, !1068, !1070, !1072, !1074, !1076, !1078, !1080, !1082, !1084, !1086, !1088, !1090, !1092, !1094, !1096, !1098, !1100, !1102, !1104, !1106, !1108, !1110, !1112, !1114, !1116, !1118, !1120, !1121, !1122, !1126, !1128, !1130}
!292 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !294, file: !295, line: 200)
!293 = !DINamespace(name: "std", scope: null)
!294 = !DISubprogram(name: "abs", linkageName: "_ZL3absi", scope: !295, file: !295, line: 30, type: !296, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!295 = !DIFile(filename: "tools/llvm-vortex/lib/clang/20/include/__clang_cuda_math_forward_declares.h", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "7fcaa66c0bf1529fc7d2359f3dc2dd30")
!296 = !DISubroutineType(types: !297)
!297 = !{!298, !298}
!298 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!299 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !300, file: !295, line: 201)
!300 = !DISubprogram(name: "acos", linkageName: "_ZL4acosf", scope: !295, file: !295, line: 32, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!301 = !DISubroutineType(types: !302)
!302 = !{!256, !256}
!303 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !304, file: !295, line: 202)
!304 = !DISubprogram(name: "acosh", linkageName: "_ZL5acoshf", scope: !295, file: !295, line: 34, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!305 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !306, file: !295, line: 203)
!306 = !DISubprogram(name: "asin", linkageName: "_ZL4asinf", scope: !295, file: !295, line: 36, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!307 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !308, file: !295, line: 204)
!308 = !DISubprogram(name: "asinh", linkageName: "_ZL5asinhf", scope: !295, file: !295, line: 38, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!309 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !310, file: !295, line: 205)
!310 = !DISubprogram(name: "atan", linkageName: "_ZL4atanf", scope: !295, file: !295, line: 42, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!311 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !312, file: !295, line: 206)
!312 = !DISubprogram(name: "atan2", linkageName: "_ZL5atan2ff", scope: !295, file: !295, line: 40, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!313 = !DISubroutineType(types: !314)
!314 = !{!256, !256, !256}
!315 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !316, file: !295, line: 207)
!316 = !DISubprogram(name: "atanh", linkageName: "_ZL5atanhf", scope: !295, file: !295, line: 44, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!317 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !318, file: !295, line: 208)
!318 = !DISubprogram(name: "cbrt", linkageName: "_ZL4cbrtf", scope: !295, file: !295, line: 46, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!319 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !320, file: !295, line: 209)
!320 = !DISubprogram(name: "ceil", linkageName: "_ZL4ceilf", scope: !295, file: !295, line: 48, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!321 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !322, file: !295, line: 210)
!322 = !DISubprogram(name: "copysign", linkageName: "_ZL8copysignff", scope: !295, file: !295, line: 50, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!323 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !324, file: !295, line: 211)
!324 = !DISubprogram(name: "cos", linkageName: "_ZL3cosf", scope: !295, file: !295, line: 52, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!325 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !326, file: !295, line: 212)
!326 = !DISubprogram(name: "cosh", linkageName: "_ZL4coshf", scope: !295, file: !295, line: 54, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!327 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !328, file: !295, line: 213)
!328 = !DISubprogram(name: "erf", linkageName: "_ZL3erff", scope: !295, file: !295, line: 58, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!329 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !330, file: !295, line: 214)
!330 = !DISubprogram(name: "erfc", linkageName: "_ZL4erfcf", scope: !295, file: !295, line: 56, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!331 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !332, file: !295, line: 215)
!332 = !DISubprogram(name: "exp", linkageName: "_ZL3expf", scope: !295, file: !295, line: 62, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!333 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !334, file: !295, line: 216)
!334 = !DISubprogram(name: "exp2", linkageName: "_ZL4exp2f", scope: !295, file: !295, line: 60, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!335 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !336, file: !295, line: 217)
!336 = !DISubprogram(name: "expm1", linkageName: "_ZL5expm1f", scope: !295, file: !295, line: 64, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!337 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !338, file: !295, line: 218)
!338 = !DISubprogram(name: "fabs", linkageName: "_ZL4fabsf", scope: !295, file: !295, line: 66, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!339 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !340, file: !295, line: 219)
!340 = !DISubprogram(name: "fdim", linkageName: "_ZL4fdimff", scope: !295, file: !295, line: 68, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!341 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !342, file: !295, line: 220)
!342 = !DISubprogram(name: "floor", linkageName: "_ZL5floorf", scope: !295, file: !295, line: 70, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!343 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !344, file: !295, line: 221)
!344 = !DISubprogram(name: "fma", linkageName: "_ZL3fmafff", scope: !295, file: !295, line: 72, type: !345, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!345 = !DISubroutineType(types: !346)
!346 = !{!256, !256, !256, !256}
!347 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !348, file: !295, line: 222)
!348 = !DISubprogram(name: "fmax", linkageName: "_ZL4fmaxff", scope: !295, file: !295, line: 74, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!349 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !350, file: !295, line: 223)
!350 = !DISubprogram(name: "fmin", linkageName: "_ZL4fminff", scope: !295, file: !295, line: 76, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!351 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !352, file: !295, line: 224)
!352 = !DISubprogram(name: "fmod", linkageName: "_ZL4fmodff", scope: !295, file: !295, line: 78, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!353 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !354, file: !295, line: 225)
!354 = !DISubprogram(name: "fpclassify", linkageName: "_ZL10fpclassifyf", scope: !295, file: !295, line: 80, type: !355, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!355 = !DISubroutineType(types: !356)
!356 = !{!298, !256}
!357 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !358, file: !295, line: 226)
!358 = !DISubprogram(name: "frexp", linkageName: "_ZL5frexpfPi", scope: !295, file: !295, line: 82, type: !359, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!359 = !DISubroutineType(types: !360)
!360 = !{!256, !256, !361}
!361 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !298, size: 64)
!362 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !363, file: !295, line: 227)
!363 = !DISubprogram(name: "hypot", linkageName: "_ZL5hypotff", scope: !295, file: !295, line: 84, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!364 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !365, file: !295, line: 228)
!365 = !DISubprogram(name: "ilogb", linkageName: "_ZL5ilogbf", scope: !295, file: !295, line: 86, type: !355, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!366 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !367, file: !295, line: 229)
!367 = !DISubprogram(name: "isfinite", linkageName: "_ZL8isfinitef", scope: !295, file: !295, line: 91, type: !368, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!368 = !DISubroutineType(types: !369)
!369 = !{!370, !256}
!370 = !DIBasicType(name: "bool", size: 8, encoding: DW_ATE_boolean)
!371 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !372, file: !295, line: 230)
!372 = !DISubprogram(name: "isgreater", linkageName: "_ZL9isgreaterff", scope: !295, file: !295, line: 95, type: !373, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!373 = !DISubroutineType(types: !374)
!374 = !{!370, !256, !256}
!375 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !376, file: !295, line: 231)
!376 = !DISubprogram(name: "isgreaterequal", linkageName: "_ZL14isgreaterequalff", scope: !295, file: !295, line: 94, type: !373, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!377 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !378, file: !295, line: 232)
!378 = !DISubprogram(name: "isinf", linkageName: "_ZL5isinff", scope: !295, file: !295, line: 100, type: !368, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!379 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !380, file: !295, line: 233)
!380 = !DISubprogram(name: "isless", linkageName: "_ZL6islessff", scope: !295, file: !295, line: 104, type: !373, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!381 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !382, file: !295, line: 234)
!382 = !DISubprogram(name: "islessequal", linkageName: "_ZL11islessequalff", scope: !295, file: !295, line: 103, type: !373, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!383 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !384, file: !295, line: 235)
!384 = !DISubprogram(name: "islessgreater", linkageName: "_ZL13islessgreaterff", scope: !295, file: !295, line: 106, type: !373, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!385 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !386, file: !295, line: 236)
!386 = !DISubprogram(name: "isnan", linkageName: "_ZL5isnanf", scope: !295, file: !295, line: 111, type: !368, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!387 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !388, file: !295, line: 237)
!388 = !DISubprogram(name: "isnormal", linkageName: "_ZL8isnormalf", scope: !295, file: !295, line: 113, type: !368, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!389 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !390, file: !295, line: 238)
!390 = !DISubprogram(name: "isunordered", linkageName: "_ZL11isunorderedff", scope: !295, file: !295, line: 115, type: !373, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!391 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !392, file: !295, line: 239)
!392 = !DISubprogram(name: "labs", linkageName: "_ZL4labsl", scope: !295, file: !295, line: 116, type: !393, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!393 = !DISubroutineType(types: !394)
!394 = !{!395, !395}
!395 = !DIBasicType(name: "long", size: 64, encoding: DW_ATE_signed)
!396 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !397, file: !295, line: 240)
!397 = !DISubprogram(name: "ldexp", linkageName: "_ZL5ldexpfi", scope: !295, file: !295, line: 118, type: !398, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!398 = !DISubroutineType(types: !399)
!399 = !{!256, !256, !298}
!400 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !401, file: !295, line: 241)
!401 = !DISubprogram(name: "lgamma", linkageName: "_ZL6lgammaf", scope: !295, file: !295, line: 120, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!402 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !403, file: !295, line: 242)
!403 = !DISubprogram(name: "llabs", linkageName: "_ZL5llabsx", scope: !295, file: !295, line: 121, type: !404, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!404 = !DISubroutineType(types: !405)
!405 = !{!406, !406}
!406 = !DIBasicType(name: "long long", size: 64, encoding: DW_ATE_signed)
!407 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !408, file: !295, line: 243)
!408 = !DISubprogram(name: "llrint", linkageName: "_ZL6llrintf", scope: !295, file: !295, line: 123, type: !409, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!409 = !DISubroutineType(types: !410)
!410 = !{!406, !256}
!411 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !412, file: !295, line: 244)
!412 = !DISubprogram(name: "log", linkageName: "_ZL3logf", scope: !295, file: !295, line: 133, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!413 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !414, file: !295, line: 245)
!414 = !DISubprogram(name: "log10", linkageName: "_ZL5log10f", scope: !295, file: !295, line: 125, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!415 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !416, file: !295, line: 246)
!416 = !DISubprogram(name: "log1p", linkageName: "_ZL5log1pf", scope: !295, file: !295, line: 127, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!417 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !418, file: !295, line: 247)
!418 = !DISubprogram(name: "log2", linkageName: "_ZL4log2f", scope: !295, file: !295, line: 129, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!419 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !420, file: !295, line: 248)
!420 = !DISubprogram(name: "logb", linkageName: "_ZL4logbf", scope: !295, file: !295, line: 131, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!421 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !422, file: !295, line: 249)
!422 = !DISubprogram(name: "lrint", linkageName: "_ZL5lrintf", scope: !295, file: !295, line: 135, type: !423, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!423 = !DISubroutineType(types: !424)
!424 = !{!395, !256}
!425 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !426, file: !295, line: 250)
!426 = !DISubprogram(name: "lround", linkageName: "_ZL6lroundf", scope: !295, file: !295, line: 137, type: !423, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!427 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !428, file: !295, line: 251)
!428 = !DISubprogram(name: "llround", linkageName: "_ZL7llroundf", scope: !295, file: !295, line: 138, type: !409, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!429 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !430, file: !295, line: 252)
!430 = !DISubprogram(name: "modf", linkageName: "_ZL4modffPf", scope: !295, file: !295, line: 140, type: !431, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!431 = !DISubroutineType(types: !432)
!432 = !{!256, !256, !255}
!433 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !434, file: !295, line: 253)
!434 = !DISubprogram(name: "nan", linkageName: "_ZL3nanPKc", scope: !295, file: !295, line: 141, type: !435, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!435 = !DISubroutineType(types: !436)
!436 = !{!437, !438}
!437 = !DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)
!438 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !4, size: 64)
!439 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !440, file: !295, line: 254)
!440 = !DISubprogram(name: "nanf", linkageName: "_ZL4nanfPKc", scope: !295, file: !295, line: 142, type: !441, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!441 = !DISubroutineType(types: !442)
!442 = !{!256, !438}
!443 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !444, file: !295, line: 255)
!444 = !DISubprogram(name: "nearbyint", linkageName: "_ZL9nearbyintf", scope: !295, file: !295, line: 144, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!445 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !446, file: !295, line: 256)
!446 = !DISubprogram(name: "nextafter", linkageName: "_ZL9nextafterff", scope: !295, file: !295, line: 146, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!447 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !448, file: !295, line: 257)
!448 = !DISubprogram(name: "pow", linkageName: "_ZL3powfi", scope: !295, file: !295, line: 150, type: !398, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!449 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !450, file: !295, line: 258)
!450 = !DISubprogram(name: "remainder", linkageName: "_ZL9remainderff", scope: !295, file: !295, line: 152, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!451 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !452, file: !295, line: 259)
!452 = !DISubprogram(name: "remquo", linkageName: "_ZL6remquoffPi", scope: !295, file: !295, line: 154, type: !453, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!453 = !DISubroutineType(types: !454)
!454 = !{!256, !256, !256, !361}
!455 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !456, file: !295, line: 260)
!456 = !DISubprogram(name: "rint", linkageName: "_ZL4rintf", scope: !295, file: !295, line: 156, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!457 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !458, file: !295, line: 261)
!458 = !DISubprogram(name: "round", linkageName: "_ZL5roundf", scope: !295, file: !295, line: 158, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!459 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !460, file: !295, line: 262)
!460 = !DISubprogram(name: "scalbln", linkageName: "_ZL7scalblnfl", scope: !295, file: !295, line: 160, type: !461, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!461 = !DISubroutineType(types: !462)
!462 = !{!256, !256, !395}
!463 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !464, file: !295, line: 263)
!464 = !DISubprogram(name: "scalbn", linkageName: "_ZL6scalbnfi", scope: !295, file: !295, line: 162, type: !398, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!465 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !466, file: !295, line: 264)
!466 = !DISubprogram(name: "signbit", linkageName: "_ZL7signbitf", scope: !295, file: !295, line: 167, type: !368, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!467 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !468, file: !295, line: 265)
!468 = !DISubprogram(name: "sin", linkageName: "_ZL3sinf", scope: !295, file: !295, line: 169, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!469 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !470, file: !295, line: 266)
!470 = !DISubprogram(name: "sinh", linkageName: "_ZL4sinhf", scope: !295, file: !295, line: 171, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!471 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !472, file: !295, line: 267)
!472 = !DISubprogram(name: "sqrt", linkageName: "_ZL4sqrtf", scope: !295, file: !295, line: 173, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!473 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !474, file: !295, line: 268)
!474 = !DISubprogram(name: "tan", linkageName: "_ZL3tanf", scope: !295, file: !295, line: 175, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!475 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !476, file: !295, line: 269)
!476 = !DISubprogram(name: "tanh", linkageName: "_ZL4tanhf", scope: !295, file: !295, line: 177, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!477 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !478, file: !295, line: 270)
!478 = !DISubprogram(name: "tgamma", linkageName: "_ZL6tgammaf", scope: !295, file: !295, line: 179, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!479 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !480, file: !295, line: 271)
!480 = !DISubprogram(name: "trunc", linkageName: "_ZL5truncf", scope: !295, file: !295, line: 181, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!481 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !482, file: !484, line: 52)
!482 = !DISubprogram(name: "abs", scope: !483, file: !483, line: 848, type: !296, flags: DIFlagPrototyped, spFlags: 0)
!483 = !DIFile(filename: "/usr/include/stdlib.h", directory: "", checksumkind: CSK_MD5, checksum: "02258fad21adf111bb9df9825e61954a")
!484 = !DIFile(filename: "/lib/gcc/x86_64-linux-gnu/11/../../../../include/c++/11/bits/std_abs.h", directory: "")
!485 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !486, file: !490, line: 83)
!486 = !DISubprogram(name: "acos", scope: !487, file: !487, line: 53, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!487 = !DIFile(filename: "/usr/include/x86_64-linux-gnu/bits/mathcalls.h", directory: "", checksumkind: CSK_MD5, checksum: "8c6e2d0d2bda65bc5ba1ca02b65383b7")
!488 = !DISubroutineType(types: !489)
!489 = !{!437, !437}
!490 = !DIFile(filename: "/lib/gcc/x86_64-linux-gnu/11/../../../../include/c++/11/cmath", directory: "")
!491 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !492, file: !490, line: 102)
!492 = !DISubprogram(name: "asin", scope: !487, file: !487, line: 55, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!493 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !494, file: !490, line: 121)
!494 = !DISubprogram(name: "atan", scope: !487, file: !487, line: 57, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!495 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !496, file: !490, line: 140)
!496 = !DISubprogram(name: "atan2", scope: !487, file: !487, line: 59, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!497 = !DISubroutineType(types: !498)
!498 = !{!437, !437, !437}
!499 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !500, file: !490, line: 161)
!500 = !DISubprogram(name: "ceil", scope: !487, file: !487, line: 159, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!501 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !502, file: !490, line: 180)
!502 = !DISubprogram(name: "cos", scope: !487, file: !487, line: 62, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!503 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !504, file: !490, line: 199)
!504 = !DISubprogram(name: "cosh", scope: !487, file: !487, line: 71, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!505 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !506, file: !490, line: 218)
!506 = !DISubprogram(name: "exp", scope: !487, file: !487, line: 95, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!507 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !508, file: !490, line: 237)
!508 = !DISubprogram(name: "fabs", scope: !487, file: !487, line: 162, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!509 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !510, file: !490, line: 256)
!510 = !DISubprogram(name: "floor", scope: !487, file: !487, line: 165, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!511 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !512, file: !490, line: 275)
!512 = !DISubprogram(name: "fmod", scope: !487, file: !487, line: 168, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!513 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !514, file: !490, line: 296)
!514 = !DISubprogram(name: "frexp", scope: !487, file: !487, line: 98, type: !515, flags: DIFlagPrototyped, spFlags: 0)
!515 = !DISubroutineType(types: !516)
!516 = !{!437, !437, !361}
!517 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !518, file: !490, line: 315)
!518 = !DISubprogram(name: "ldexp", scope: !487, file: !487, line: 101, type: !519, flags: DIFlagPrototyped, spFlags: 0)
!519 = !DISubroutineType(types: !520)
!520 = !{!437, !437, !298}
!521 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !522, file: !490, line: 334)
!522 = !DISubprogram(name: "log", scope: !487, file: !487, line: 104, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!523 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !524, file: !490, line: 353)
!524 = !DISubprogram(name: "log10", scope: !487, file: !487, line: 107, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!525 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !526, file: !490, line: 372)
!526 = !DISubprogram(name: "modf", scope: !487, file: !487, line: 110, type: !527, flags: DIFlagPrototyped, spFlags: 0)
!527 = !DISubroutineType(types: !528)
!528 = !{!437, !437, !529}
!529 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !437, size: 64)
!530 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !531, file: !490, line: 384)
!531 = !DISubprogram(name: "pow", scope: !487, file: !487, line: 140, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!532 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !533, file: !490, line: 421)
!533 = !DISubprogram(name: "sin", scope: !487, file: !487, line: 64, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!534 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !535, file: !490, line: 440)
!535 = !DISubprogram(name: "sinh", scope: !487, file: !487, line: 73, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!536 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !537, file: !490, line: 459)
!537 = !DISubprogram(name: "sqrt", scope: !487, file: !487, line: 143, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!538 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !539, file: !490, line: 478)
!539 = !DISubprogram(name: "tan", scope: !487, file: !487, line: 66, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!540 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !541, file: !490, line: 497)
!541 = !DISubprogram(name: "tanh", scope: !487, file: !487, line: 75, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!542 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !543, file: !490, line: 1065)
!543 = !DIDerivedType(tag: DW_TAG_typedef, name: "double_t", file: !544, line: 164, baseType: !437)
!544 = !DIFile(filename: "/usr/include/math.h", directory: "", checksumkind: CSK_MD5, checksum: "f3450d1d586f704597de1a1b2bed18f3")
!545 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !546, file: !490, line: 1066)
!546 = !DIDerivedType(tag: DW_TAG_typedef, name: "float_t", file: !544, line: 163, baseType: !256)
!547 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !548, file: !490, line: 1069)
!548 = !DISubprogram(name: "acosh", scope: !487, file: !487, line: 85, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!549 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !550, file: !490, line: 1070)
!550 = !DISubprogram(name: "acoshf", scope: !487, file: !487, line: 85, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!551 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !552, file: !490, line: 1071)
!552 = !DISubprogram(name: "acoshl", scope: !487, file: !487, line: 85, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!553 = !DISubroutineType(types: !554)
!554 = !{!555, !555}
!555 = !DIBasicType(name: "long double", size: 128, encoding: DW_ATE_float)
!556 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !557, file: !490, line: 1073)
!557 = !DISubprogram(name: "asinh", scope: !487, file: !487, line: 87, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!558 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !559, file: !490, line: 1074)
!559 = !DISubprogram(name: "asinhf", scope: !487, file: !487, line: 87, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!560 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !561, file: !490, line: 1075)
!561 = !DISubprogram(name: "asinhl", scope: !487, file: !487, line: 87, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!562 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !563, file: !490, line: 1077)
!563 = !DISubprogram(name: "atanh", scope: !487, file: !487, line: 89, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!564 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !565, file: !490, line: 1078)
!565 = !DISubprogram(name: "atanhf", scope: !487, file: !487, line: 89, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!566 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !567, file: !490, line: 1079)
!567 = !DISubprogram(name: "atanhl", scope: !487, file: !487, line: 89, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!568 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !569, file: !490, line: 1081)
!569 = !DISubprogram(name: "cbrt", scope: !487, file: !487, line: 152, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!570 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !571, file: !490, line: 1082)
!571 = !DISubprogram(name: "cbrtf", scope: !487, file: !487, line: 152, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!572 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !573, file: !490, line: 1083)
!573 = !DISubprogram(name: "cbrtl", scope: !487, file: !487, line: 152, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!574 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !575, file: !490, line: 1085)
!575 = !DISubprogram(name: "copysign", scope: !487, file: !487, line: 198, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!576 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !577, file: !490, line: 1086)
!577 = !DISubprogram(name: "copysignf", scope: !487, file: !487, line: 198, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!578 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !579, file: !490, line: 1087)
!579 = !DISubprogram(name: "copysignl", scope: !487, file: !487, line: 198, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!580 = !DISubroutineType(types: !581)
!581 = !{!555, !555, !555}
!582 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !583, file: !490, line: 1089)
!583 = !DISubprogram(name: "erf", scope: !487, file: !487, line: 231, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!584 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !585, file: !490, line: 1090)
!585 = !DISubprogram(name: "erff", scope: !487, file: !487, line: 231, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!586 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !587, file: !490, line: 1091)
!587 = !DISubprogram(name: "erfl", scope: !487, file: !487, line: 231, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!588 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !589, file: !490, line: 1093)
!589 = !DISubprogram(name: "erfc", scope: !487, file: !487, line: 232, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!590 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !591, file: !490, line: 1094)
!591 = !DISubprogram(name: "erfcf", scope: !487, file: !487, line: 232, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!592 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !593, file: !490, line: 1095)
!593 = !DISubprogram(name: "erfcl", scope: !487, file: !487, line: 232, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!594 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !595, file: !490, line: 1097)
!595 = !DISubprogram(name: "exp2", scope: !487, file: !487, line: 130, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!596 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !597, file: !490, line: 1098)
!597 = !DISubprogram(name: "exp2f", scope: !487, file: !487, line: 130, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!598 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !599, file: !490, line: 1099)
!599 = !DISubprogram(name: "exp2l", scope: !487, file: !487, line: 130, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!600 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !601, file: !490, line: 1101)
!601 = !DISubprogram(name: "expm1", scope: !487, file: !487, line: 119, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!602 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !603, file: !490, line: 1102)
!603 = !DISubprogram(name: "expm1f", scope: !487, file: !487, line: 119, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!604 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !605, file: !490, line: 1103)
!605 = !DISubprogram(name: "expm1l", scope: !487, file: !487, line: 119, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!606 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !607, file: !490, line: 1105)
!607 = !DISubprogram(name: "fdim", scope: !487, file: !487, line: 329, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!608 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !609, file: !490, line: 1106)
!609 = !DISubprogram(name: "fdimf", scope: !487, file: !487, line: 329, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!610 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !611, file: !490, line: 1107)
!611 = !DISubprogram(name: "fdiml", scope: !487, file: !487, line: 329, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!612 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !613, file: !490, line: 1109)
!613 = !DISubprogram(name: "fma", scope: !487, file: !487, line: 340, type: !614, flags: DIFlagPrototyped, spFlags: 0)
!614 = !DISubroutineType(types: !615)
!615 = !{!437, !437, !437, !437}
!616 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !617, file: !490, line: 1110)
!617 = !DISubprogram(name: "fmaf", scope: !487, file: !487, line: 340, type: !345, flags: DIFlagPrototyped, spFlags: 0)
!618 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !619, file: !490, line: 1111)
!619 = !DISubprogram(name: "fmal", scope: !487, file: !487, line: 340, type: !620, flags: DIFlagPrototyped, spFlags: 0)
!620 = !DISubroutineType(types: !621)
!621 = !{!555, !555, !555, !555}
!622 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !623, file: !490, line: 1113)
!623 = !DISubprogram(name: "fmax", scope: !487, file: !487, line: 333, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!624 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !625, file: !490, line: 1114)
!625 = !DISubprogram(name: "fmaxf", scope: !487, file: !487, line: 333, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!626 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !627, file: !490, line: 1115)
!627 = !DISubprogram(name: "fmaxl", scope: !487, file: !487, line: 333, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!628 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !629, file: !490, line: 1117)
!629 = !DISubprogram(name: "fmin", scope: !487, file: !487, line: 336, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!630 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !631, file: !490, line: 1118)
!631 = !DISubprogram(name: "fminf", scope: !487, file: !487, line: 336, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!632 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !633, file: !490, line: 1119)
!633 = !DISubprogram(name: "fminl", scope: !487, file: !487, line: 336, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!634 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !635, file: !490, line: 1121)
!635 = !DISubprogram(name: "hypot", scope: !487, file: !487, line: 147, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!636 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !637, file: !490, line: 1122)
!637 = !DISubprogram(name: "hypotf", scope: !487, file: !487, line: 147, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!638 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !639, file: !490, line: 1123)
!639 = !DISubprogram(name: "hypotl", scope: !487, file: !487, line: 147, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!640 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !641, file: !490, line: 1125)
!641 = !DISubprogram(name: "ilogb", scope: !487, file: !487, line: 283, type: !642, flags: DIFlagPrototyped, spFlags: 0)
!642 = !DISubroutineType(types: !643)
!643 = !{!298, !437}
!644 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !645, file: !490, line: 1126)
!645 = !DISubprogram(name: "ilogbf", scope: !487, file: !487, line: 283, type: !355, flags: DIFlagPrototyped, spFlags: 0)
!646 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !647, file: !490, line: 1127)
!647 = !DISubprogram(name: "ilogbl", scope: !487, file: !487, line: 283, type: !648, flags: DIFlagPrototyped, spFlags: 0)
!648 = !DISubroutineType(types: !649)
!649 = !{!298, !555}
!650 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !651, file: !490, line: 1129)
!651 = !DISubprogram(name: "lgamma", scope: !487, file: !487, line: 233, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!652 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !653, file: !490, line: 1130)
!653 = !DISubprogram(name: "lgammaf", scope: !487, file: !487, line: 233, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!654 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !655, file: !490, line: 1131)
!655 = !DISubprogram(name: "lgammal", scope: !487, file: !487, line: 233, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!656 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !657, file: !490, line: 1134)
!657 = !DISubprogram(name: "llrint", scope: !487, file: !487, line: 319, type: !658, flags: DIFlagPrototyped, spFlags: 0)
!658 = !DISubroutineType(types: !659)
!659 = !{!406, !437}
!660 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !661, file: !490, line: 1135)
!661 = !DISubprogram(name: "llrintf", scope: !487, file: !487, line: 319, type: !409, flags: DIFlagPrototyped, spFlags: 0)
!662 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !663, file: !490, line: 1136)
!663 = !DISubprogram(name: "llrintl", scope: !487, file: !487, line: 319, type: !664, flags: DIFlagPrototyped, spFlags: 0)
!664 = !DISubroutineType(types: !665)
!665 = !{!406, !555}
!666 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !667, file: !490, line: 1138)
!667 = !DISubprogram(name: "llround", scope: !487, file: !487, line: 325, type: !658, flags: DIFlagPrototyped, spFlags: 0)
!668 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !669, file: !490, line: 1139)
!669 = !DISubprogram(name: "llroundf", scope: !487, file: !487, line: 325, type: !409, flags: DIFlagPrototyped, spFlags: 0)
!670 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !671, file: !490, line: 1140)
!671 = !DISubprogram(name: "llroundl", scope: !487, file: !487, line: 325, type: !664, flags: DIFlagPrototyped, spFlags: 0)
!672 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !673, file: !490, line: 1143)
!673 = !DISubprogram(name: "log1p", scope: !487, file: !487, line: 122, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!674 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !675, file: !490, line: 1144)
!675 = !DISubprogram(name: "log1pf", scope: !487, file: !487, line: 122, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!676 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !677, file: !490, line: 1145)
!677 = !DISubprogram(name: "log1pl", scope: !487, file: !487, line: 122, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!678 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !679, file: !490, line: 1147)
!679 = !DISubprogram(name: "log2", scope: !487, file: !487, line: 133, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!680 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !681, file: !490, line: 1148)
!681 = !DISubprogram(name: "log2f", scope: !487, file: !487, line: 133, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!682 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !683, file: !490, line: 1149)
!683 = !DISubprogram(name: "log2l", scope: !487, file: !487, line: 133, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!684 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !685, file: !490, line: 1151)
!685 = !DISubprogram(name: "logb", scope: !487, file: !487, line: 125, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!686 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !687, file: !490, line: 1152)
!687 = !DISubprogram(name: "logbf", scope: !487, file: !487, line: 125, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!688 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !689, file: !490, line: 1153)
!689 = !DISubprogram(name: "logbl", scope: !487, file: !487, line: 125, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!690 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !691, file: !490, line: 1155)
!691 = !DISubprogram(name: "lrint", scope: !487, file: !487, line: 317, type: !692, flags: DIFlagPrototyped, spFlags: 0)
!692 = !DISubroutineType(types: !693)
!693 = !{!395, !437}
!694 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !695, file: !490, line: 1156)
!695 = !DISubprogram(name: "lrintf", scope: !487, file: !487, line: 317, type: !423, flags: DIFlagPrototyped, spFlags: 0)
!696 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !697, file: !490, line: 1157)
!697 = !DISubprogram(name: "lrintl", scope: !487, file: !487, line: 317, type: !698, flags: DIFlagPrototyped, spFlags: 0)
!698 = !DISubroutineType(types: !699)
!699 = !{!395, !555}
!700 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !701, file: !490, line: 1159)
!701 = !DISubprogram(name: "lround", scope: !487, file: !487, line: 323, type: !692, flags: DIFlagPrototyped, spFlags: 0)
!702 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !703, file: !490, line: 1160)
!703 = !DISubprogram(name: "lroundf", scope: !487, file: !487, line: 323, type: !423, flags: DIFlagPrototyped, spFlags: 0)
!704 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !705, file: !490, line: 1161)
!705 = !DISubprogram(name: "lroundl", scope: !487, file: !487, line: 323, type: !698, flags: DIFlagPrototyped, spFlags: 0)
!706 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !707, file: !490, line: 1163)
!707 = !DISubprogram(name: "nan", scope: !487, file: !487, line: 203, type: !435, flags: DIFlagPrototyped, spFlags: 0)
!708 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !709, file: !490, line: 1164)
!709 = !DISubprogram(name: "nanf", scope: !487, file: !487, line: 203, type: !441, flags: DIFlagPrototyped, spFlags: 0)
!710 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !711, file: !490, line: 1165)
!711 = !DISubprogram(name: "nanl", scope: !487, file: !487, line: 203, type: !712, flags: DIFlagPrototyped, spFlags: 0)
!712 = !DISubroutineType(types: !713)
!713 = !{!555, !438}
!714 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !715, file: !490, line: 1167)
!715 = !DISubprogram(name: "nearbyint", scope: !487, file: !487, line: 297, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!716 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !717, file: !490, line: 1168)
!717 = !DISubprogram(name: "nearbyintf", scope: !487, file: !487, line: 297, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!718 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !719, file: !490, line: 1169)
!719 = !DISubprogram(name: "nearbyintl", scope: !487, file: !487, line: 297, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!720 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !721, file: !490, line: 1171)
!721 = !DISubprogram(name: "nextafter", scope: !487, file: !487, line: 262, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!722 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !723, file: !490, line: 1172)
!723 = !DISubprogram(name: "nextafterf", scope: !487, file: !487, line: 262, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!724 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !725, file: !490, line: 1173)
!725 = !DISubprogram(name: "nextafterl", scope: !487, file: !487, line: 262, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!726 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !727, file: !490, line: 1175)
!727 = !DISubprogram(name: "nexttoward", scope: !487, file: !487, line: 264, type: !728, flags: DIFlagPrototyped, spFlags: 0)
!728 = !DISubroutineType(types: !729)
!729 = !{!437, !437, !555}
!730 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !731, file: !490, line: 1176)
!731 = !DISubprogram(name: "nexttowardf", scope: !487, file: !487, line: 264, type: !732, flags: DIFlagPrototyped, spFlags: 0)
!732 = !DISubroutineType(types: !733)
!733 = !{!256, !256, !555}
!734 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !735, file: !490, line: 1177)
!735 = !DISubprogram(name: "nexttowardl", scope: !487, file: !487, line: 264, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!736 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !737, file: !490, line: 1179)
!737 = !DISubprogram(name: "remainder", scope: !487, file: !487, line: 275, type: !497, flags: DIFlagPrototyped, spFlags: 0)
!738 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !739, file: !490, line: 1180)
!739 = !DISubprogram(name: "remainderf", scope: !487, file: !487, line: 275, type: !313, flags: DIFlagPrototyped, spFlags: 0)
!740 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !741, file: !490, line: 1181)
!741 = !DISubprogram(name: "remainderl", scope: !487, file: !487, line: 275, type: !580, flags: DIFlagPrototyped, spFlags: 0)
!742 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !743, file: !490, line: 1183)
!743 = !DISubprogram(name: "remquo", scope: !487, file: !487, line: 310, type: !744, flags: DIFlagPrototyped, spFlags: 0)
!744 = !DISubroutineType(types: !745)
!745 = !{!437, !437, !437, !361}
!746 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !747, file: !490, line: 1184)
!747 = !DISubprogram(name: "remquof", scope: !487, file: !487, line: 310, type: !453, flags: DIFlagPrototyped, spFlags: 0)
!748 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !749, file: !490, line: 1185)
!749 = !DISubprogram(name: "remquol", scope: !487, file: !487, line: 310, type: !750, flags: DIFlagPrototyped, spFlags: 0)
!750 = !DISubroutineType(types: !751)
!751 = !{!555, !555, !555, !361}
!752 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !753, file: !490, line: 1187)
!753 = !DISubprogram(name: "rint", scope: !487, file: !487, line: 259, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!754 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !755, file: !490, line: 1188)
!755 = !DISubprogram(name: "rintf", scope: !487, file: !487, line: 259, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!756 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !757, file: !490, line: 1189)
!757 = !DISubprogram(name: "rintl", scope: !487, file: !487, line: 259, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!758 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !759, file: !490, line: 1191)
!759 = !DISubprogram(name: "round", scope: !487, file: !487, line: 301, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!760 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !761, file: !490, line: 1192)
!761 = !DISubprogram(name: "roundf", scope: !487, file: !487, line: 301, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!762 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !763, file: !490, line: 1193)
!763 = !DISubprogram(name: "roundl", scope: !487, file: !487, line: 301, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!764 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !765, file: !490, line: 1195)
!765 = !DISubprogram(name: "scalbln", scope: !487, file: !487, line: 293, type: !766, flags: DIFlagPrototyped, spFlags: 0)
!766 = !DISubroutineType(types: !767)
!767 = !{!437, !437, !395}
!768 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !769, file: !490, line: 1196)
!769 = !DISubprogram(name: "scalblnf", scope: !487, file: !487, line: 293, type: !461, flags: DIFlagPrototyped, spFlags: 0)
!770 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !771, file: !490, line: 1197)
!771 = !DISubprogram(name: "scalblnl", scope: !487, file: !487, line: 293, type: !772, flags: DIFlagPrototyped, spFlags: 0)
!772 = !DISubroutineType(types: !773)
!773 = !{!555, !555, !395}
!774 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !775, file: !490, line: 1199)
!775 = !DISubprogram(name: "scalbn", scope: !487, file: !487, line: 279, type: !519, flags: DIFlagPrototyped, spFlags: 0)
!776 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !777, file: !490, line: 1200)
!777 = !DISubprogram(name: "scalbnf", scope: !487, file: !487, line: 279, type: !398, flags: DIFlagPrototyped, spFlags: 0)
!778 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !779, file: !490, line: 1201)
!779 = !DISubprogram(name: "scalbnl", scope: !487, file: !487, line: 279, type: !780, flags: DIFlagPrototyped, spFlags: 0)
!780 = !DISubroutineType(types: !781)
!781 = !{!555, !555, !298}
!782 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !783, file: !490, line: 1203)
!783 = !DISubprogram(name: "tgamma", scope: !487, file: !487, line: 238, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!784 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !785, file: !490, line: 1204)
!785 = !DISubprogram(name: "tgammaf", scope: !487, file: !487, line: 238, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!786 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !787, file: !490, line: 1205)
!787 = !DISubprogram(name: "tgammal", scope: !487, file: !487, line: 238, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!788 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !789, file: !490, line: 1207)
!789 = !DISubprogram(name: "trunc", scope: !487, file: !487, line: 305, type: !488, flags: DIFlagPrototyped, spFlags: 0)
!790 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !791, file: !490, line: 1208)
!791 = !DISubprogram(name: "truncf", scope: !487, file: !487, line: 305, type: !301, flags: DIFlagPrototyped, spFlags: 0)
!792 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !793, file: !490, line: 1209)
!793 = !DISubprogram(name: "truncl", scope: !487, file: !487, line: 305, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!794 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !795, file: !797, line: 127)
!795 = !DIDerivedType(tag: DW_TAG_typedef, name: "div_t", file: !483, line: 63, baseType: !796)
!796 = !DICompositeType(tag: DW_TAG_structure_type, file: !483, line: 59, size: 64, flags: DIFlagFwdDecl, identifier: "_ZTS5div_t")
!797 = !DIFile(filename: "/lib/gcc/x86_64-linux-gnu/11/../../../../include/c++/11/cstdlib", directory: "")
!798 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !799, file: !797, line: 128)
!799 = !DIDerivedType(tag: DW_TAG_typedef, name: "ldiv_t", file: !483, line: 71, baseType: !800)
!800 = distinct !DICompositeType(tag: DW_TAG_structure_type, file: !483, line: 67, size: 128, flags: DIFlagTypePassByValue, elements: !801, identifier: "_ZTS6ldiv_t")
!801 = !{!802, !803}
!802 = !DIDerivedType(tag: DW_TAG_member, name: "quot", scope: !800, file: !483, line: 69, baseType: !395, size: 64)
!803 = !DIDerivedType(tag: DW_TAG_member, name: "rem", scope: !800, file: !483, line: 70, baseType: !395, size: 64, offset: 64)
!804 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !805, file: !797, line: 130)
!805 = !DISubprogram(name: "abort", scope: !483, file: !483, line: 598, type: !806, flags: DIFlagPrototyped | DIFlagNoReturn, spFlags: 0)
!806 = !DISubroutineType(types: !807)
!807 = !{null}
!808 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !809, file: !797, line: 134)
!809 = !DISubprogram(name: "atexit", scope: !483, file: !483, line: 602, type: !810, flags: DIFlagPrototyped, spFlags: 0)
!810 = !DISubroutineType(types: !811)
!811 = !{!298, !812}
!812 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !806, size: 64)
!813 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !814, file: !797, line: 137)
!814 = !DISubprogram(name: "at_quick_exit", scope: !483, file: !483, line: 607, type: !810, flags: DIFlagPrototyped, spFlags: 0)
!815 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !816, file: !797, line: 140)
!816 = !DISubprogram(name: "atof", scope: !483, file: !483, line: 102, type: !435, flags: DIFlagPrototyped, spFlags: 0)
!817 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !818, file: !797, line: 141)
!818 = !DISubprogram(name: "atoi", scope: !483, file: !483, line: 105, type: !819, flags: DIFlagPrototyped, spFlags: 0)
!819 = !DISubroutineType(types: !820)
!820 = !{!298, !438}
!821 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !822, file: !797, line: 142)
!822 = !DISubprogram(name: "atol", scope: !483, file: !483, line: 108, type: !823, flags: DIFlagPrototyped, spFlags: 0)
!823 = !DISubroutineType(types: !824)
!824 = !{!395, !438}
!825 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !826, file: !797, line: 143)
!826 = !DISubprogram(name: "bsearch", scope: !483, file: !483, line: 828, type: !827, flags: DIFlagPrototyped, spFlags: 0)
!827 = !DISubroutineType(types: !828)
!828 = !{!258, !829, !829, !252, !252, !831}
!829 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !830, size: 64)
!830 = !DIDerivedType(tag: DW_TAG_const_type, baseType: null)
!831 = !DIDerivedType(tag: DW_TAG_typedef, name: "__compar_fn_t", file: !483, line: 816, baseType: !832)
!832 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !833, size: 64)
!833 = !DISubroutineType(types: !834)
!834 = !{!298, !829, !829}
!835 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !836, file: !797, line: 144)
!836 = !DISubprogram(name: "calloc", scope: !483, file: !483, line: 543, type: !837, flags: DIFlagPrototyped, spFlags: 0)
!837 = !DISubroutineType(types: !838)
!838 = !{!258, !252, !252}
!839 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !840, file: !797, line: 145)
!840 = !DISubprogram(name: "div", scope: !483, file: !483, line: 860, type: !841, flags: DIFlagPrototyped, spFlags: 0)
!841 = !DISubroutineType(types: !842)
!842 = !{!795, !298, !298}
!843 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !844, file: !797, line: 146)
!844 = !DISubprogram(name: "exit", scope: !483, file: !483, line: 624, type: !845, flags: DIFlagPrototyped | DIFlagNoReturn, spFlags: 0)
!845 = !DISubroutineType(types: !846)
!846 = !{null, !298}
!847 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !848, file: !797, line: 147)
!848 = !DISubprogram(name: "free", scope: !483, file: !483, line: 555, type: !849, flags: DIFlagPrototyped, spFlags: 0)
!849 = !DISubroutineType(types: !850)
!850 = !{null, !258}
!851 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !852, file: !797, line: 148)
!852 = !DISubprogram(name: "getenv", scope: !483, file: !483, line: 641, type: !853, flags: DIFlagPrototyped, spFlags: 0)
!853 = !DISubroutineType(types: !854)
!854 = !{!855, !438}
!855 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !5, size: 64)
!856 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !857, file: !797, line: 149)
!857 = !DISubprogram(name: "labs", scope: !483, file: !483, line: 849, type: !393, flags: DIFlagPrototyped, spFlags: 0)
!858 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !859, file: !797, line: 150)
!859 = !DISubprogram(name: "ldiv", scope: !483, file: !483, line: 862, type: !860, flags: DIFlagPrototyped, spFlags: 0)
!860 = !DISubroutineType(types: !861)
!861 = !{!799, !395, !395}
!862 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !863, file: !797, line: 151)
!863 = !DISubprogram(name: "malloc", scope: !483, file: !483, line: 540, type: !864, flags: DIFlagPrototyped, spFlags: 0)
!864 = !DISubroutineType(types: !865)
!865 = !{!258, !252}
!866 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !867, file: !797, line: 153)
!867 = !DISubprogram(name: "mblen", scope: !483, file: !483, line: 930, type: !868, flags: DIFlagPrototyped, spFlags: 0)
!868 = !DISubroutineType(types: !869)
!869 = !{!298, !438, !252}
!870 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !871, file: !797, line: 154)
!871 = !DISubprogram(name: "mbstowcs", scope: !483, file: !483, line: 941, type: !872, flags: DIFlagPrototyped, spFlags: 0)
!872 = !DISubroutineType(types: !873)
!873 = !{!252, !874, !877, !252}
!874 = !DIDerivedType(tag: DW_TAG_restrict_type, baseType: !875)
!875 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !876, size: 64)
!876 = !DIBasicType(name: "wchar_t", size: 32, encoding: DW_ATE_signed)
!877 = !DIDerivedType(tag: DW_TAG_restrict_type, baseType: !438)
!878 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !879, file: !797, line: 155)
!879 = !DISubprogram(name: "mbtowc", scope: !483, file: !483, line: 933, type: !880, flags: DIFlagPrototyped, spFlags: 0)
!880 = !DISubroutineType(types: !881)
!881 = !{!298, !874, !877, !252}
!882 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !883, file: !797, line: 157)
!883 = !DISubprogram(name: "qsort", scope: !483, file: !483, line: 838, type: !884, flags: DIFlagPrototyped, spFlags: 0)
!884 = !DISubroutineType(types: !885)
!885 = !{null, !258, !252, !252, !831}
!886 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !887, file: !797, line: 160)
!887 = !DISubprogram(name: "quick_exit", scope: !483, file: !483, line: 630, type: !845, flags: DIFlagPrototyped | DIFlagNoReturn, spFlags: 0)
!888 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !889, file: !797, line: 163)
!889 = !DISubprogram(name: "rand", scope: !483, file: !483, line: 454, type: !890, flags: DIFlagPrototyped, spFlags: 0)
!890 = !DISubroutineType(types: !891)
!891 = !{!298}
!892 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !893, file: !797, line: 164)
!893 = !DISubprogram(name: "realloc", scope: !483, file: !483, line: 551, type: !894, flags: DIFlagPrototyped, spFlags: 0)
!894 = !DISubroutineType(types: !895)
!895 = !{!258, !258, !252}
!896 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !897, file: !797, line: 165)
!897 = !DISubprogram(name: "srand", scope: !483, file: !483, line: 456, type: !898, flags: DIFlagPrototyped, spFlags: 0)
!898 = !DISubroutineType(types: !899)
!899 = !{null, !114}
!900 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !901, file: !797, line: 166)
!901 = !DISubprogram(name: "strtod", scope: !483, file: !483, line: 118, type: !902, flags: DIFlagPrototyped, spFlags: 0)
!902 = !DISubroutineType(types: !903)
!903 = !{!437, !877, !904}
!904 = !DIDerivedType(tag: DW_TAG_restrict_type, baseType: !905)
!905 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !855, size: 64)
!906 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !907, file: !797, line: 167)
!907 = !DISubprogram(name: "strtol", scope: !483, file: !483, line: 177, type: !908, flags: DIFlagPrototyped, spFlags: 0)
!908 = !DISubroutineType(types: !909)
!909 = !{!395, !877, !904, !298}
!910 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !911, file: !797, line: 168)
!911 = !DISubprogram(name: "strtoul", scope: !483, file: !483, line: 181, type: !912, flags: DIFlagPrototyped, spFlags: 0)
!912 = !DISubroutineType(types: !913)
!913 = !{!254, !877, !904, !298}
!914 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !915, file: !797, line: 169)
!915 = !DISubprogram(name: "system", scope: !483, file: !483, line: 791, type: !819, flags: DIFlagPrototyped, spFlags: 0)
!916 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !917, file: !797, line: 171)
!917 = !DISubprogram(name: "wcstombs", scope: !483, file: !483, line: 945, type: !918, flags: DIFlagPrototyped, spFlags: 0)
!918 = !DISubroutineType(types: !919)
!919 = !{!252, !920, !921, !252}
!920 = !DIDerivedType(tag: DW_TAG_restrict_type, baseType: !855)
!921 = !DIDerivedType(tag: DW_TAG_restrict_type, baseType: !922)
!922 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !923, size: 64)
!923 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !876)
!924 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !925, file: !797, line: 172)
!925 = !DISubprogram(name: "wctomb", scope: !483, file: !483, line: 937, type: !926, flags: DIFlagPrototyped, spFlags: 0)
!926 = !DISubroutineType(types: !927)
!927 = !{!298, !855, !876}
!928 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !930, file: !797, line: 200)
!929 = !DINamespace(name: "__gnu_cxx", scope: null)
!930 = !DIDerivedType(tag: DW_TAG_typedef, name: "lldiv_t", file: !483, line: 81, baseType: !931)
!931 = distinct !DICompositeType(tag: DW_TAG_structure_type, file: !483, line: 77, size: 128, flags: DIFlagTypePassByValue, elements: !932, identifier: "_ZTS7lldiv_t")
!932 = !{!933, !934}
!933 = !DIDerivedType(tag: DW_TAG_member, name: "quot", scope: !931, file: !483, line: 79, baseType: !406, size: 64)
!934 = !DIDerivedType(tag: DW_TAG_member, name: "rem", scope: !931, file: !483, line: 80, baseType: !406, size: 64, offset: 64)
!935 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !936, file: !797, line: 206)
!936 = !DISubprogram(name: "_Exit", scope: !483, file: !483, line: 636, type: !845, flags: DIFlagPrototyped | DIFlagNoReturn, spFlags: 0)
!937 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !938, file: !797, line: 210)
!938 = !DISubprogram(name: "llabs", scope: !483, file: !483, line: 852, type: !404, flags: DIFlagPrototyped, spFlags: 0)
!939 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !940, file: !797, line: 216)
!940 = !DISubprogram(name: "lldiv", scope: !483, file: !483, line: 866, type: !941, flags: DIFlagPrototyped, spFlags: 0)
!941 = !DISubroutineType(types: !942)
!942 = !{!930, !406, !406}
!943 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !944, file: !797, line: 227)
!944 = !DISubprogram(name: "atoll", scope: !483, file: !483, line: 113, type: !945, flags: DIFlagPrototyped, spFlags: 0)
!945 = !DISubroutineType(types: !946)
!946 = !{!406, !438}
!947 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !948, file: !797, line: 228)
!948 = !DISubprogram(name: "strtoll", scope: !483, file: !483, line: 201, type: !949, flags: DIFlagPrototyped, spFlags: 0)
!949 = !DISubroutineType(types: !950)
!950 = !{!406, !877, !904, !298}
!951 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !952, file: !797, line: 229)
!952 = !DISubprogram(name: "strtoull", scope: !483, file: !483, line: 206, type: !953, flags: DIFlagPrototyped, spFlags: 0)
!953 = !DISubroutineType(types: !954)
!954 = !{!94, !877, !904, !298}
!955 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !956, file: !797, line: 231)
!956 = !DISubprogram(name: "strtof", scope: !483, file: !483, line: 124, type: !957, flags: DIFlagPrototyped, spFlags: 0)
!957 = !DISubroutineType(types: !958)
!958 = !{!256, !877, !904}
!959 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !929, entity: !960, file: !797, line: 232)
!960 = !DISubprogram(name: "strtold", scope: !483, file: !483, line: 127, type: !961, flags: DIFlagPrototyped, spFlags: 0)
!961 = !DISubroutineType(types: !962)
!962 = !{!555, !877, !904}
!963 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !930, file: !797, line: 240)
!964 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !936, file: !797, line: 242)
!965 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !938, file: !797, line: 244)
!966 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !967, file: !797, line: 245)
!967 = !DISubprogram(name: "div", linkageName: "_ZN9__gnu_cxx3divExx", scope: !929, file: !797, line: 213, type: !941, flags: DIFlagPrototyped, spFlags: 0)
!968 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !940, file: !797, line: 246)
!969 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !944, file: !797, line: 248)
!970 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !956, file: !797, line: 249)
!971 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !948, file: !797, line: 250)
!972 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !952, file: !797, line: 251)
!973 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !960, file: !797, line: 252)
!974 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !805, file: !975, line: 38)
!975 = !DIFile(filename: "/lib/gcc/x86_64-linux-gnu/11/../../../../include/c++/11/stdlib.h", directory: "", checksumkind: CSK_MD5, checksum: "0f5b773a303c24013fb112082e6d18a5")
!976 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !809, file: !975, line: 39)
!977 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !844, file: !975, line: 40)
!978 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !814, file: !975, line: 43)
!979 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !887, file: !975, line: 46)
!980 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !795, file: !975, line: 51)
!981 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !799, file: !975, line: 52)
!982 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !983, file: !975, line: 54)
!983 = !DISubprogram(name: "abs", linkageName: "_ZSt3abse", scope: !293, file: !484, line: 79, type: !553, flags: DIFlagPrototyped, spFlags: 0)
!984 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !816, file: !975, line: 55)
!985 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !818, file: !975, line: 56)
!986 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !822, file: !975, line: 57)
!987 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !826, file: !975, line: 58)
!988 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !836, file: !975, line: 59)
!989 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !967, file: !975, line: 60)
!990 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !848, file: !975, line: 61)
!991 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !852, file: !975, line: 62)
!992 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !857, file: !975, line: 63)
!993 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !859, file: !975, line: 64)
!994 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !863, file: !975, line: 65)
!995 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !867, file: !975, line: 67)
!996 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !871, file: !975, line: 68)
!997 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !879, file: !975, line: 69)
!998 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !883, file: !975, line: 71)
!999 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !889, file: !975, line: 72)
!1000 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !893, file: !975, line: 73)
!1001 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !897, file: !975, line: 74)
!1002 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !901, file: !975, line: 75)
!1003 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !907, file: !975, line: 76)
!1004 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !911, file: !975, line: 77)
!1005 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !915, file: !975, line: 78)
!1006 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !917, file: !975, line: 80)
!1007 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !925, file: !975, line: 81)
!1008 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1009, file: !1011, line: 443)
!1009 = !DISubprogram(name: "acosf", linkageName: "_ZL5acosff", scope: !1010, file: !1010, line: 63, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1010 = !DIFile(filename: "tools/llvm-vortex/lib/clang/20/include/__clang_cuda_math.h", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "149aea8ba4c919503546188b5df45fdb")
!1011 = !DIFile(filename: "tools/llvm-vortex/lib/clang/20/include/__clang_cuda_cmath.h", directory: "/home/build-local", checksumkind: CSK_MD5, checksum: "3d0d88afe6654d905aa65f6ef63eb849")
!1012 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1013, file: !1011, line: 444)
!1013 = !DISubprogram(name: "acoshf", linkageName: "_ZL6acoshff", scope: !1010, file: !1010, line: 65, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1014 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1015, file: !1011, line: 445)
!1015 = !DISubprogram(name: "asinf", linkageName: "_ZL5asinff", scope: !1010, file: !1010, line: 67, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1016 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1017, file: !1011, line: 446)
!1017 = !DISubprogram(name: "asinhf", linkageName: "_ZL6asinhff", scope: !1010, file: !1010, line: 69, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1018 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1019, file: !1011, line: 447)
!1019 = !DISubprogram(name: "atan2f", linkageName: "_ZL6atan2fff", scope: !1010, file: !1010, line: 72, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1020 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1021, file: !1011, line: 448)
!1021 = !DISubprogram(name: "atanf", linkageName: "_ZL5atanff", scope: !1010, file: !1010, line: 73, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1022 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1023, file: !1011, line: 449)
!1023 = !DISubprogram(name: "atanhf", linkageName: "_ZL6atanhff", scope: !1010, file: !1010, line: 75, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1024 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1025, file: !1011, line: 450)
!1025 = !DISubprogram(name: "cbrtf", linkageName: "_ZL5cbrtff", scope: !1010, file: !1010, line: 77, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1026 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1027, file: !1011, line: 451)
!1027 = !DISubprogram(name: "ceilf", linkageName: "_ZL5ceilff", scope: !1010, file: !1010, line: 79, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1028 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1029, file: !1011, line: 452)
!1029 = !DISubprogram(name: "copysignf", linkageName: "_ZL9copysignfff", scope: !1010, file: !1010, line: 83, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1030 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1031, file: !1011, line: 453)
!1031 = !DISubprogram(name: "cosf", linkageName: "_ZL4cosff", scope: !1010, file: !1010, line: 87, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1032 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1033, file: !1011, line: 454)
!1033 = !DISubprogram(name: "coshf", linkageName: "_ZL5coshff", scope: !1010, file: !1010, line: 91, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1034 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1035, file: !1011, line: 455)
!1035 = !DISubprogram(name: "erfcf", linkageName: "_ZL5erfcff", scope: !1010, file: !1010, line: 100, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1036 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1037, file: !1011, line: 456)
!1037 = !DISubprogram(name: "erff", linkageName: "_ZL4erfff", scope: !1010, file: !1010, line: 105, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1038 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1039, file: !1011, line: 457)
!1039 = !DISubprogram(name: "exp2f", linkageName: "_ZL5exp2ff", scope: !1010, file: !1010, line: 112, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1040 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1041, file: !1011, line: 458)
!1041 = !DISubprogram(name: "expf", linkageName: "_ZL4expff", scope: !1010, file: !1010, line: 113, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1042 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1043, file: !1011, line: 459)
!1043 = !DISubprogram(name: "expm1f", linkageName: "_ZL6expm1ff", scope: !1010, file: !1010, line: 115, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1044 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1045, file: !1011, line: 460)
!1045 = !DISubprogram(name: "fabsf", linkageName: "_ZL5fabsff", scope: !1010, file: !1010, line: 116, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1046 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1047, file: !1011, line: 461)
!1047 = !DISubprogram(name: "fdimf", linkageName: "_ZL5fdimfff", scope: !1010, file: !1010, line: 118, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1048 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1049, file: !1011, line: 462)
!1049 = !DISubprogram(name: "floorf", linkageName: "_ZL6floorff", scope: !1010, file: !1010, line: 128, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1050 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1051, file: !1011, line: 463)
!1051 = !DISubprogram(name: "fmaf", linkageName: "_ZL4fmaffff", scope: !1010, file: !1010, line: 132, type: !345, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1052 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1053, file: !1011, line: 464)
!1053 = !DISubprogram(name: "fmaxf", linkageName: "_ZL5fmaxfff", scope: !1010, file: !1010, line: 136, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1054 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1055, file: !1011, line: 465)
!1055 = !DISubprogram(name: "fminf", linkageName: "_ZL5fminfff", scope: !1010, file: !1010, line: 138, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1056 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1057, file: !1011, line: 466)
!1057 = !DISubprogram(name: "fmodf", linkageName: "_ZL5fmodfff", scope: !1010, file: !1010, line: 140, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1058 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1059, file: !1011, line: 467)
!1059 = !DISubprogram(name: "frexpf", linkageName: "_ZL6frexpffPi", scope: !1010, file: !1010, line: 142, type: !359, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1060 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1061, file: !1011, line: 468)
!1061 = !DISubprogram(name: "hypotf", linkageName: "_ZL6hypotfff", scope: !1010, file: !1010, line: 144, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1062 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1063, file: !1011, line: 469)
!1063 = !DISubprogram(name: "ilogbf", linkageName: "_ZL6ilogbff", scope: !1010, file: !1010, line: 146, type: !355, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1064 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1065, file: !1011, line: 470)
!1065 = !DISubprogram(name: "ldexpf", linkageName: "_ZL6ldexpffi", scope: !1010, file: !1010, line: 159, type: !398, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1066 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1067, file: !1011, line: 471)
!1067 = !DISubprogram(name: "lgammaf", linkageName: "_ZL7lgammaff", scope: !1010, file: !1010, line: 161, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1068 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1069, file: !1011, line: 472)
!1069 = !DISubprogram(name: "llrintf", linkageName: "_ZL7llrintff", scope: !1010, file: !1010, line: 170, type: !409, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1070 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1071, file: !1011, line: 473)
!1071 = !DISubprogram(name: "llroundf", linkageName: "_ZL8llroundff", scope: !1010, file: !1010, line: 172, type: !409, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1072 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1073, file: !1011, line: 474)
!1073 = !DISubprogram(name: "log10f", linkageName: "_ZL6log10ff", scope: !1010, file: !1010, line: 177, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1074 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1075, file: !1011, line: 475)
!1075 = !DISubprogram(name: "log1pf", linkageName: "_ZL6log1pff", scope: !1010, file: !1010, line: 179, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1076 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1077, file: !1011, line: 476)
!1077 = !DISubprogram(name: "log2f", linkageName: "_ZL5log2ff", scope: !1010, file: !1010, line: 181, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1078 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1079, file: !1011, line: 477)
!1079 = !DISubprogram(name: "logbf", linkageName: "_ZL5logbff", scope: !1010, file: !1010, line: 185, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1080 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1081, file: !1011, line: 478)
!1081 = !DISubprogram(name: "logf", linkageName: "_ZL4logff", scope: !1010, file: !1010, line: 186, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1082 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1083, file: !1011, line: 479)
!1083 = !DISubprogram(name: "lrintf", linkageName: "_ZL6lrintff", scope: !1010, file: !1010, line: 191, type: !423, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1084 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1085, file: !1011, line: 480)
!1085 = !DISubprogram(name: "lroundf", linkageName: "_ZL7lroundff", scope: !1010, file: !1010, line: 193, type: !423, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1086 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1087, file: !1011, line: 481)
!1087 = !DISubprogram(name: "modff", linkageName: "_ZL5modfffPf", scope: !1010, file: !1010, line: 203, type: !431, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1088 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1089, file: !1011, line: 482)
!1089 = !DISubprogram(name: "nearbyintf", linkageName: "_ZL10nearbyintff", scope: !1010, file: !1010, line: 205, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1090 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1091, file: !1011, line: 483)
!1091 = !DISubprogram(name: "nextafterf", linkageName: "_ZL10nextafterfff", scope: !1010, file: !1010, line: 209, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1092 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1093, file: !1011, line: 484)
!1093 = !DISubprogram(name: "powf", linkageName: "_ZL4powfff", scope: !1010, file: !1010, line: 235, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1094 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1095, file: !1011, line: 485)
!1095 = !DISubprogram(name: "remainderf", linkageName: "_ZL10remainderfff", scope: !1010, file: !1010, line: 243, type: !313, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1096 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1097, file: !1011, line: 486)
!1097 = !DISubprogram(name: "remquof", linkageName: "_ZL7remquofffPi", scope: !1010, file: !1010, line: 249, type: !453, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1098 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1099, file: !1011, line: 487)
!1099 = !DISubprogram(name: "rintf", linkageName: "_ZL5rintff", scope: !1010, file: !1010, line: 260, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1100 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1101, file: !1011, line: 488)
!1101 = !DISubprogram(name: "roundf", linkageName: "_ZL6roundff", scope: !1010, file: !1010, line: 174, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1102 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1103, file: !1011, line: 489)
!1103 = !DISubprogram(name: "scalblnf", linkageName: "_ZL8scalblnffl", scope: !1010, file: !1010, line: 290, type: !461, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1104 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1105, file: !1011, line: 490)
!1105 = !DISubprogram(name: "scalbnf", linkageName: "_ZL7scalbnffi", scope: !1010, file: !1010, line: 282, type: !398, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1106 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1107, file: !1011, line: 491)
!1107 = !DISubprogram(name: "sinf", linkageName: "_ZL4sinff", scope: !1010, file: !1010, line: 310, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1108 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1109, file: !1011, line: 492)
!1109 = !DISubprogram(name: "sinhf", linkageName: "_ZL5sinhff", scope: !1010, file: !1010, line: 314, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1110 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1111, file: !1011, line: 493)
!1111 = !DISubprogram(name: "sqrtf", linkageName: "_ZL5sqrtff", scope: !1010, file: !1010, line: 318, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1112 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1113, file: !1011, line: 494)
!1113 = !DISubprogram(name: "tanf", linkageName: "_ZL4tanff", scope: !1010, file: !1010, line: 320, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1114 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1115, file: !1011, line: 495)
!1115 = !DISubprogram(name: "tanhf", linkageName: "_ZL5tanhff", scope: !1010, file: !1010, line: 322, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1116 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1117, file: !1011, line: 496)
!1117 = !DISubprogram(name: "tgammaf", linkageName: "_ZL7tgammaff", scope: !1010, file: !1010, line: 324, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1118 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !293, entity: !1119, file: !1011, line: 497)
!1119 = !DISubprogram(name: "truncf", linkageName: "_ZL6truncff", scope: !1010, file: !1010, line: 326, type: !301, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!1120 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !91, entity: !259, file: !89, line: 171)
!1121 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !91, entity: !88, file: !89, line: 172)
!1122 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !91, entity: !1123, file: !89, line: 202)
!1123 = !DISubprogram(name: "is_exactly", linkageName: "_ZN2nv6target6detail10is_exactlyENS1_11sm_selectorE", scope: !90, file: !89, line: 142, type: !1124, flags: DIFlagPrototyped, spFlags: 0)
!1124 = !DISubroutineType(types: !1125)
!1125 = !{!259, !88}
!1126 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !91, entity: !1127, file: !89, line: 203)
!1127 = !DISubprogram(name: "provides", linkageName: "_ZN2nv6target6detail8providesENS1_11sm_selectorE", scope: !90, file: !89, line: 147, type: !1124, flags: DIFlagPrototyped, spFlags: 0)
!1128 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !983, file: !1129, line: 38)
!1129 = !DIFile(filename: "/lib/gcc/x86_64-linux-gnu/11/../../../../include/c++/11/math.h", directory: "", checksumkind: CSK_MD5, checksum: "a990cded20a6fb8dad866460b8c40922")
!1130 = !DIImportedEntity(tag: DW_TAG_imported_declaration, scope: !85, entity: !1131, file: !1129, line: 54)
!1131 = !DISubprogram(name: "modf", linkageName: "_ZSt4modfePe", scope: !293, file: !490, line: 380, type: !1132, flags: DIFlagPrototyped, spFlags: 0)
!1132 = !DISubroutineType(types: !1133)
!1133 = !{!555, !555, !1134}
!1134 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !555, size: 64)
!1135 = !{!"clang version 20.1.8 (https://github.com/vortexgpgpu/llvm.git a0df07abbec2fd58d9f38ffc9902d2a97da8c6f6)"}
!1136 = distinct !DISubprogram(name: "vectorAdd", linkageName: "_Z24__device_stub__vectorAddPKfS0_Pfi", scope: !2, file: !2, line: 19, type: !1137, scopeLine: 20, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition, unit: !85, retainedNodes: !1141)
!1137 = !DISubroutineType(types: !1138)
!1138 = !{null, !1139, !1139, !255, !298}
!1139 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !1140, size: 64)
!1140 = !DIDerivedType(tag: DW_TAG_const_type, baseType: !256)
!1141 = !{}
!1142 = !DILocalVariable(name: "A", arg: 1, scope: !1136, file: !2, line: 19, type: !1139)
!1143 = !DILocation(line: 19, column: 40, scope: !1136)
!1144 = !DILocalVariable(name: "B", arg: 2, scope: !1136, file: !2, line: 19, type: !1139)
!1145 = !DILocation(line: 19, column: 56, scope: !1136)
!1146 = !DILocalVariable(name: "C", arg: 3, scope: !1136, file: !2, line: 19, type: !255)
!1147 = !DILocation(line: 19, column: 66, scope: !1136)
!1148 = !DILocalVariable(name: "numElements", arg: 4, scope: !1136, file: !2, line: 20, type: !298)
!1149 = !DILocation(line: 20, column: 31, scope: !1136)
!1150 = !DILocation(line: 20, column: 44, scope: !1136)
!1151 = !DILocation(line: 25, column: 1, scope: !1136)
!1152 = distinct !DISubprogram(name: "main", scope: !2, file: !2, line: 34, type: !1153, scopeLine: 34, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition, unit: !85, retainedNodes: !1141)
!1153 = !DISubroutineType(types: !1154)
!1154 = !{!298, !298, !905}
!1155 = !DILocalVariable(name: "argc", arg: 1, scope: !1152, file: !2, line: 34, type: !298)
!1156 = !DILocation(line: 34, column: 14, scope: !1152)
!1157 = !DILocalVariable(name: "argv", arg: 2, scope: !1152, file: !2, line: 34, type: !905)
!1158 = !DILocation(line: 34, column: 27, scope: !1152)
!1159 = !DILocalVariable(name: "numElements", scope: !1152, file: !2, line: 36, type: !298)
!1160 = !DILocation(line: 36, column: 7, scope: !1152)
!1161 = !DILocalVariable(name: "threadsPerBlock", scope: !1152, file: !2, line: 37, type: !298)
!1162 = !DILocation(line: 37, column: 7, scope: !1152)
!1163 = !DILocalVariable(name: "opt", scope: !1152, file: !2, line: 39, type: !298)
!1164 = !DILocation(line: 39, column: 7, scope: !1152)
!1165 = !DILocation(line: 40, column: 3, scope: !1152)
!1166 = !DILocation(line: 40, column: 24, scope: !1152)
!1167 = !DILocation(line: 40, column: 30, scope: !1152)
!1168 = !DILocation(line: 40, column: 17, scope: !1152)
!1169 = !DILocation(line: 40, column: 15, scope: !1152)
!1170 = !DILocation(line: 40, column: 46, scope: !1152)
!1171 = !DILocation(line: 41, column: 13, scope: !1172)
!1172 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 40, column: 53)
!1173 = !DILocation(line: 41, column: 5, scope: !1172)
!1174 = !DILocation(line: 42, column: 36, scope: !1175)
!1175 = distinct !DILexicalBlock(scope: !1172, file: !2, line: 41, column: 18)
!1176 = !DILocation(line: 42, column: 31, scope: !1175)
!1177 = !DILocation(line: 42, column: 29, scope: !1175)
!1178 = !DILocation(line: 42, column: 45, scope: !1175)
!1179 = !DILocation(line: 43, column: 40, scope: !1175)
!1180 = !DILocation(line: 43, column: 35, scope: !1175)
!1181 = !DILocation(line: 43, column: 33, scope: !1175)
!1182 = !DILocation(line: 43, column: 49, scope: !1175)
!1183 = !DILocation(line: 44, column: 23, scope: !1175)
!1184 = !DILocation(line: 44, column: 17, scope: !1175)
!1185 = !DILocation(line: 44, column: 33, scope: !1175)
!1186 = !DILocation(line: 45, column: 23, scope: !1175)
!1187 = !DILocation(line: 45, column: 17, scope: !1175)
!1188 = !DILocation(line: 45, column: 33, scope: !1175)
!1189 = distinct !{!1189, !1165, !1190, !1191}
!1190 = !DILocation(line: 47, column: 3, scope: !1152)
!1191 = !{!"llvm.loop.mustprogress"}
!1192 = !DILocation(line: 48, column: 7, scope: !1193)
!1193 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 48, column: 7)
!1194 = !DILocation(line: 48, column: 19, scope: !1193)
!1195 = !DILocation(line: 48, column: 24, scope: !1193)
!1196 = !DILocation(line: 48, column: 27, scope: !1193)
!1197 = !DILocation(line: 48, column: 43, scope: !1193)
!1198 = !DILocation(line: 49, column: 13, scope: !1199)
!1199 = distinct !DILexicalBlock(scope: !1193, file: !2, line: 48, column: 49)
!1200 = !DILocation(line: 49, column: 5, scope: !1199)
!1201 = !DILocation(line: 50, column: 5, scope: !1199)
!1202 = !DILocation(line: 54, column: 10, scope: !1152)
!1203 = !DILocation(line: 54, column: 23, scope: !1152)
!1204 = !DILocation(line: 53, column: 3, scope: !1152)
!1205 = !DILocalVariable(name: "size", scope: !1152, file: !2, line: 56, type: !252)
!1206 = !DILocation(line: 56, column: 10, scope: !1152)
!1207 = !DILocation(line: 56, column: 25, scope: !1152)
!1208 = !DILocation(line: 56, column: 37, scope: !1152)
!1209 = !DILocalVariable(name: "h_A", scope: !1152, file: !2, line: 59, type: !255)
!1210 = !DILocation(line: 59, column: 10, scope: !1152)
!1211 = !DILocation(line: 59, column: 31, scope: !1152)
!1212 = !DILocation(line: 59, column: 24, scope: !1152)
!1213 = !DILocalVariable(name: "h_B", scope: !1152, file: !2, line: 60, type: !255)
!1214 = !DILocation(line: 60, column: 10, scope: !1152)
!1215 = !DILocation(line: 60, column: 31, scope: !1152)
!1216 = !DILocation(line: 60, column: 24, scope: !1152)
!1217 = !DILocalVariable(name: "h_C", scope: !1152, file: !2, line: 61, type: !255)
!1218 = !DILocation(line: 61, column: 10, scope: !1152)
!1219 = !DILocation(line: 61, column: 31, scope: !1152)
!1220 = !DILocation(line: 61, column: 24, scope: !1152)
!1221 = !DILocation(line: 62, column: 8, scope: !1222)
!1222 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 62, column: 7)
!1223 = !DILocation(line: 62, column: 12, scope: !1222)
!1224 = !DILocation(line: 62, column: 16, scope: !1222)
!1225 = !DILocation(line: 62, column: 20, scope: !1222)
!1226 = !DILocation(line: 62, column: 24, scope: !1222)
!1227 = !DILocation(line: 63, column: 13, scope: !1228)
!1228 = distinct !DILexicalBlock(scope: !1222, file: !2, line: 62, column: 29)
!1229 = !DILocation(line: 63, column: 5, scope: !1228)
!1230 = !DILocation(line: 64, column: 5, scope: !1228)
!1231 = !DILocalVariable(name: "i", scope: !1232, file: !2, line: 68, type: !298)
!1232 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 68, column: 3)
!1233 = !DILocation(line: 68, column: 12, scope: !1232)
!1234 = !DILocation(line: 68, column: 8, scope: !1232)
!1235 = !DILocation(line: 68, column: 19, scope: !1236)
!1236 = distinct !DILexicalBlock(scope: !1232, file: !2, line: 68, column: 3)
!1237 = !DILocation(line: 68, column: 23, scope: !1236)
!1238 = !DILocation(line: 68, column: 21, scope: !1236)
!1239 = !DILocation(line: 68, column: 3, scope: !1232)
!1240 = !DILocation(line: 69, column: 14, scope: !1241)
!1241 = distinct !DILexicalBlock(scope: !1236, file: !2, line: 68, column: 41)
!1242 = !DILocation(line: 69, column: 21, scope: !1241)
!1243 = !DILocation(line: 69, column: 5, scope: !1241)
!1244 = !DILocation(line: 69, column: 9, scope: !1241)
!1245 = !DILocation(line: 69, column: 12, scope: !1241)
!1246 = !DILocation(line: 70, column: 14, scope: !1241)
!1247 = !DILocation(line: 70, column: 21, scope: !1241)
!1248 = !DILocation(line: 70, column: 5, scope: !1241)
!1249 = !DILocation(line: 70, column: 9, scope: !1241)
!1250 = !DILocation(line: 70, column: 12, scope: !1241)
!1251 = !DILocation(line: 71, column: 3, scope: !1241)
!1252 = !DILocation(line: 68, column: 36, scope: !1236)
!1253 = !DILocation(line: 68, column: 3, scope: !1236)
!1254 = distinct !{!1254, !1239, !1255, !1191}
!1255 = !DILocation(line: 71, column: 3, scope: !1232)
!1256 = !DILocalVariable(name: "d_A", scope: !1152, file: !2, line: 74, type: !255)
!1257 = !DILocation(line: 74, column: 10, scope: !1152)
!1258 = !DILocalVariable(name: "d_B", scope: !1152, file: !2, line: 74, type: !255)
!1259 = !DILocation(line: 74, column: 23, scope: !1152)
!1260 = !DILocalVariable(name: "d_C", scope: !1152, file: !2, line: 74, type: !255)
!1261 = !DILocation(line: 74, column: 36, scope: !1152)
!1262 = !DILocalVariable(name: "err", scope: !1152, file: !2, line: 75, type: !1263)
!1263 = !DIDerivedType(tag: DW_TAG_typedef, name: "cudaError_t", file: !113, line: 2792, baseType: !112)
!1264 = !DILocation(line: 75, column: 15, scope: !1152)
!1265 = !DILocation(line: 77, column: 34, scope: !1152)
!1266 = !DILocation(line: 77, column: 9, scope: !1152)
!1267 = !DILocation(line: 77, column: 7, scope: !1152)
!1268 = !DILocation(line: 78, column: 7, scope: !1269)
!1269 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 78, column: 7)
!1270 = !DILocation(line: 78, column: 11, scope: !1269)
!1271 = !DILocation(line: 79, column: 13, scope: !1272)
!1272 = distinct !DILexicalBlock(scope: !1269, file: !2, line: 78, column: 27)
!1273 = !DILocation(line: 80, column: 32, scope: !1272)
!1274 = !DILocation(line: 80, column: 13, scope: !1272)
!1275 = !DILocation(line: 79, column: 5, scope: !1272)
!1276 = !DILocation(line: 81, column: 5, scope: !1272)
!1277 = !DILocation(line: 83, column: 34, scope: !1152)
!1278 = !DILocation(line: 83, column: 9, scope: !1152)
!1279 = !DILocation(line: 83, column: 7, scope: !1152)
!1280 = !DILocation(line: 84, column: 7, scope: !1281)
!1281 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 84, column: 7)
!1282 = !DILocation(line: 84, column: 11, scope: !1281)
!1283 = !DILocation(line: 85, column: 13, scope: !1284)
!1284 = distinct !DILexicalBlock(scope: !1281, file: !2, line: 84, column: 27)
!1285 = !DILocation(line: 86, column: 32, scope: !1284)
!1286 = !DILocation(line: 86, column: 13, scope: !1284)
!1287 = !DILocation(line: 85, column: 5, scope: !1284)
!1288 = !DILocation(line: 87, column: 5, scope: !1284)
!1289 = !DILocation(line: 89, column: 34, scope: !1152)
!1290 = !DILocation(line: 89, column: 9, scope: !1152)
!1291 = !DILocation(line: 89, column: 7, scope: !1152)
!1292 = !DILocation(line: 90, column: 7, scope: !1293)
!1293 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 90, column: 7)
!1294 = !DILocation(line: 90, column: 11, scope: !1293)
!1295 = !DILocation(line: 91, column: 13, scope: !1296)
!1296 = distinct !DILexicalBlock(scope: !1293, file: !2, line: 90, column: 27)
!1297 = !DILocation(line: 92, column: 32, scope: !1296)
!1298 = !DILocation(line: 92, column: 13, scope: !1296)
!1299 = !DILocation(line: 91, column: 5, scope: !1296)
!1300 = !DILocation(line: 93, column: 5, scope: !1296)
!1301 = !DILocation(line: 97, column: 3, scope: !1152)
!1302 = !DILocation(line: 98, column: 20, scope: !1152)
!1303 = !DILocation(line: 98, column: 25, scope: !1152)
!1304 = !DILocation(line: 98, column: 30, scope: !1152)
!1305 = !DILocation(line: 98, column: 9, scope: !1152)
!1306 = !DILocation(line: 98, column: 7, scope: !1152)
!1307 = !DILocation(line: 99, column: 7, scope: !1308)
!1308 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 99, column: 7)
!1309 = !DILocation(line: 99, column: 11, scope: !1308)
!1310 = !DILocation(line: 100, column: 13, scope: !1311)
!1311 = distinct !DILexicalBlock(scope: !1308, file: !2, line: 99, column: 27)
!1312 = !DILocation(line: 100, column: 62, scope: !1311)
!1313 = !DILocation(line: 100, column: 43, scope: !1311)
!1314 = !DILocation(line: 100, column: 5, scope: !1311)
!1315 = !DILocation(line: 101, column: 5, scope: !1311)
!1316 = !DILocation(line: 103, column: 20, scope: !1152)
!1317 = !DILocation(line: 103, column: 25, scope: !1152)
!1318 = !DILocation(line: 103, column: 30, scope: !1152)
!1319 = !DILocation(line: 103, column: 9, scope: !1152)
!1320 = !DILocation(line: 103, column: 7, scope: !1152)
!1321 = !DILocation(line: 104, column: 7, scope: !1322)
!1322 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 104, column: 7)
!1323 = !DILocation(line: 104, column: 11, scope: !1322)
!1324 = !DILocation(line: 105, column: 13, scope: !1325)
!1325 = distinct !DILexicalBlock(scope: !1322, file: !2, line: 104, column: 27)
!1326 = !DILocation(line: 105, column: 62, scope: !1325)
!1327 = !DILocation(line: 105, column: 43, scope: !1325)
!1328 = !DILocation(line: 105, column: 5, scope: !1325)
!1329 = !DILocation(line: 106, column: 5, scope: !1325)
!1330 = !DILocalVariable(name: "blocksPerGrid", scope: !1152, file: !2, line: 110, type: !298)
!1331 = !DILocation(line: 110, column: 7, scope: !1152)
!1332 = !DILocation(line: 110, column: 24, scope: !1152)
!1333 = !DILocation(line: 110, column: 38, scope: !1152)
!1334 = !DILocation(line: 110, column: 36, scope: !1152)
!1335 = !DILocation(line: 110, column: 54, scope: !1152)
!1336 = !DILocation(line: 110, column: 61, scope: !1152)
!1337 = !DILocation(line: 110, column: 59, scope: !1152)
!1338 = !DILocation(line: 112, column: 10, scope: !1152)
!1339 = !DILocation(line: 112, column: 25, scope: !1152)
!1340 = !DILocation(line: 111, column: 3, scope: !1152)
!1341 = !DILocation(line: 114, column: 15, scope: !1152)
!1342 = !DILocation(line: 114, column: 30, scope: !1152)
!1343 = !DILocation(line: 114, column: 12, scope: !1152)
!1344 = !DILocation(line: 114, column: 3, scope: !1152)
!1345 = !DILocation(line: 114, column: 49, scope: !1152)
!1346 = !DILocation(line: 114, column: 54, scope: !1152)
!1347 = !DILocation(line: 114, column: 59, scope: !1152)
!1348 = !DILocation(line: 114, column: 64, scope: !1152)
!1349 = !DILocation(line: 115, column: 9, scope: !1152)
!1350 = !DILocation(line: 115, column: 7, scope: !1152)
!1351 = !DILocation(line: 116, column: 7, scope: !1352)
!1352 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 116, column: 7)
!1353 = !DILocation(line: 116, column: 11, scope: !1352)
!1354 = !DILocation(line: 117, column: 13, scope: !1355)
!1355 = distinct !DILexicalBlock(scope: !1352, file: !2, line: 116, column: 27)
!1356 = !DILocation(line: 117, column: 70, scope: !1355)
!1357 = !DILocation(line: 117, column: 51, scope: !1355)
!1358 = !DILocation(line: 117, column: 5, scope: !1355)
!1359 = !DILocation(line: 118, column: 5, scope: !1355)
!1360 = !DILocation(line: 120, column: 9, scope: !1152)
!1361 = !DILocation(line: 120, column: 7, scope: !1152)
!1362 = !DILocation(line: 121, column: 7, scope: !1363)
!1363 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 121, column: 7)
!1364 = !DILocation(line: 121, column: 11, scope: !1363)
!1365 = !DILocation(line: 122, column: 13, scope: !1366)
!1366 = distinct !DILexicalBlock(scope: !1363, file: !2, line: 121, column: 27)
!1367 = !DILocation(line: 123, column: 32, scope: !1366)
!1368 = !DILocation(line: 123, column: 13, scope: !1366)
!1369 = !DILocation(line: 122, column: 5, scope: !1366)
!1370 = !DILocation(line: 124, column: 5, scope: !1366)
!1371 = !DILocation(line: 128, column: 3, scope: !1152)
!1372 = !DILocation(line: 129, column: 20, scope: !1152)
!1373 = !DILocation(line: 129, column: 25, scope: !1152)
!1374 = !DILocation(line: 129, column: 30, scope: !1152)
!1375 = !DILocation(line: 129, column: 9, scope: !1152)
!1376 = !DILocation(line: 129, column: 7, scope: !1152)
!1377 = !DILocation(line: 130, column: 7, scope: !1378)
!1378 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 130, column: 7)
!1379 = !DILocation(line: 130, column: 11, scope: !1378)
!1380 = !DILocation(line: 131, column: 13, scope: !1381)
!1381 = distinct !DILexicalBlock(scope: !1378, file: !2, line: 130, column: 27)
!1382 = !DILocation(line: 131, column: 62, scope: !1381)
!1383 = !DILocation(line: 131, column: 43, scope: !1381)
!1384 = !DILocation(line: 131, column: 5, scope: !1381)
!1385 = !DILocation(line: 132, column: 5, scope: !1381)
!1386 = !DILocalVariable(name: "i", scope: !1387, file: !2, line: 136, type: !298)
!1387 = distinct !DILexicalBlock(scope: !1152, file: !2, line: 136, column: 3)
!1388 = !DILocation(line: 136, column: 12, scope: !1387)
!1389 = !DILocation(line: 136, column: 8, scope: !1387)
!1390 = !DILocation(line: 136, column: 19, scope: !1391)
!1391 = distinct !DILexicalBlock(scope: !1387, file: !2, line: 136, column: 3)
!1392 = !DILocation(line: 136, column: 23, scope: !1391)
!1393 = !DILocation(line: 136, column: 21, scope: !1391)
!1394 = !DILocation(line: 136, column: 3, scope: !1387)
!1395 = !DILocation(line: 137, column: 15, scope: !1396)
!1396 = distinct !DILexicalBlock(scope: !1397, file: !2, line: 137, column: 9)
!1397 = distinct !DILexicalBlock(scope: !1391, file: !2, line: 136, column: 41)
!1398 = !DILocation(line: 137, column: 19, scope: !1396)
!1399 = !DILocation(line: 137, column: 24, scope: !1396)
!1400 = !DILocation(line: 137, column: 28, scope: !1396)
!1401 = !DILocation(line: 137, column: 22, scope: !1396)
!1402 = !DILocation(line: 137, column: 33, scope: !1396)
!1403 = !DILocation(line: 137, column: 37, scope: !1396)
!1404 = !DILocation(line: 137, column: 31, scope: !1396)
!1405 = !DILocation(line: 137, column: 9, scope: !1396)
!1406 = !DILocation(line: 137, column: 41, scope: !1396)
!1407 = !DILocation(line: 138, column: 15, scope: !1408)
!1408 = distinct !DILexicalBlock(scope: !1396, file: !2, line: 137, column: 50)
!1409 = !DILocation(line: 138, column: 70, scope: !1408)
!1410 = !DILocation(line: 138, column: 7, scope: !1408)
!1411 = !DILocation(line: 139, column: 7, scope: !1408)
!1412 = !DILocation(line: 141, column: 3, scope: !1397)
!1413 = !DILocation(line: 136, column: 36, scope: !1391)
!1414 = !DILocation(line: 136, column: 3, scope: !1391)
!1415 = distinct !{!1415, !1394, !1416, !1191}
!1416 = !DILocation(line: 141, column: 3, scope: !1387)
!1417 = !DILocation(line: 142, column: 3, scope: !1152)
!1418 = !DILocation(line: 145, column: 12, scope: !1152)
!1419 = !DILocation(line: 145, column: 3, scope: !1152)
!1420 = !DILocation(line: 146, column: 12, scope: !1152)
!1421 = !DILocation(line: 146, column: 3, scope: !1152)
!1422 = !DILocation(line: 147, column: 12, scope: !1152)
!1423 = !DILocation(line: 147, column: 3, scope: !1152)
!1424 = !DILocation(line: 148, column: 8, scope: !1152)
!1425 = !DILocation(line: 148, column: 3, scope: !1152)
!1426 = !DILocation(line: 149, column: 8, scope: !1152)
!1427 = !DILocation(line: 149, column: 3, scope: !1152)
!1428 = !DILocation(line: 150, column: 8, scope: !1152)
!1429 = !DILocation(line: 150, column: 3, scope: !1152)
!1430 = !DILocation(line: 151, column: 3, scope: !1152)
!1431 = !DILocation(line: 152, column: 3, scope: !1152)
!1432 = !DILocation(line: 153, column: 1, scope: !1152)
!1433 = distinct !DISubprogram(name: "usage", linkageName: "_ZL5usagePKc", scope: !2, file: !2, line: 27, type: !1434, scopeLine: 27, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !85, retainedNodes: !1141)
!1434 = !DISubroutineType(types: !1435)
!1435 = !{null, !438}
!1436 = !DILocalVariable(name: "prog", arg: 1, scope: !1433, file: !2, line: 27, type: !438)
!1437 = !DILocation(line: 27, column: 31, scope: !1433)
!1438 = !DILocation(line: 31, column: 36, scope: !1433)
!1439 = !DILocation(line: 28, column: 3, scope: !1433)
!1440 = !DILocation(line: 32, column: 1, scope: !1433)
!1441 = distinct !DISubprogram(name: "dim3", linkageName: "_ZN4dim3C2Ejjj", scope: !266, file: !267, line: 423, type: !273, scopeLine: 423, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition, unit: !85, declaration: !272, retainedNodes: !1141)
!1442 = !DILocalVariable(name: "this", arg: 1, scope: !1441, type: !1443, flags: DIFlagArtificial | DIFlagObjectPointer)
!1443 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !266, size: 64)
!1444 = !DILocation(line: 0, scope: !1441)
!1445 = !DILocalVariable(name: "vx", arg: 2, scope: !1441, file: !267, line: 423, type: !114)
!1446 = !DILocation(line: 423, column: 53, scope: !1441)
!1447 = !DILocalVariable(name: "vy", arg: 3, scope: !1441, file: !267, line: 423, type: !114)
!1448 = !DILocation(line: 423, column: 74, scope: !1441)
!1449 = !DILocalVariable(name: "vz", arg: 4, scope: !1441, file: !267, line: 423, type: !114)
!1450 = !DILocation(line: 423, column: 95, scope: !1441)
!1451 = !DILocation(line: 423, column: 105, scope: !1441)
!1452 = !DILocation(line: 423, column: 107, scope: !1441)
!1453 = !DILocation(line: 423, column: 112, scope: !1441)
!1454 = !DILocation(line: 423, column: 114, scope: !1441)
!1455 = !DILocation(line: 423, column: 119, scope: !1441)
!1456 = !DILocation(line: 423, column: 121, scope: !1441)
!1457 = !DILocation(line: 423, column: 126, scope: !1441)
