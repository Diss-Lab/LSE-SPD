; ===============================
; AHK 主控脚本 - 激光扫描振镜多普勒系统
; ===============================
; 功能：自动化控制多普勒采集 + 激光振镜扫描
; 启动热键：Ctrl+Alt+S（单次扫描）
;          Ctrl+Alt+M（多点扫描）
; 终止热键：Ctrl+Alt+X（紧急停止）
; AHK 版本：v2.0.19
; MATLAB 版本：R2014a
; MATLAB 脚本：move_galvo_once.m
; ===============================

#Requires AutoHotkey v2.0
#SingleInstance Force
SetWorkingDir(A_ScriptDir)
CoordMode("Mouse", "Screen")

; ===============================
; 全局配置区（根据实际情况修改）
; ===============================

; MATLAB 路径（根据你的安装路径修改）
matlabExe := "D:\Program Files\MATLAB\R2014a\bin\matlab.exe"

; 多普勒软件坐标（需要实际测量）
DopplerStartX := 583    ; "单次扫描"按钮 X 坐标
DopplerStartY := 64    ; "单次扫描"按钮 Y 坐标

; OK_Button
OKX := 1037
OKY := 675
; 时序参数
AcquisitionTime := 5000  ; 多普勒采集时间（毫秒）
SaveDelay := 500         ; 保存操作延迟（毫秒）

; 数据保存路径
SaveFolder := "C:\Users\TJU\Desktop\zyt\260116_test\"  ; 数据保存文件夹（可修改为绝对路径）

; 振镜串口参数
SerialPort := "COM14"     ; 根据实际串口号修改
BaudRate := 115200
FocalLength := 200       ; 场镜焦距（mm）

; 扫描点阵参数（蛇形扫描）
ScanStartX := -10        ; 起始 X 坐标（mm）
ScanStartY := -10        ; 起始 Y 坐标（mm）
ScanStepX := 5           ; X 方向步长（mm）
ScanStepY := 5           ; Y 方向步长（mm）
ScanCountX := 2          ; X 方向点数
ScanCountY := 2          ; Y 方向点数

; 状态标志
isRunning := false
shouldStop := false

; ===============================
; 热键定义
; ===============================

; Ctrl+Alt+S：单次扫描流程
^!s:: {
    global isRunning, shouldStop

    if (isRunning) {
        MsgBox("已有流程正在运行，请等待完成或按 Ctrl+Alt+X 终止", "警告", "Icon! 16")
        return
    }

    result := MsgBox(
        "即将执行单次扫描流程：`n`n1. 点击多普勒单次扫描`n2. 等待采集完成`n3. 保存数据`n4. 控制振镜移动`n`n请确认多普勒软件已打开，是否继续？",
        "确认",
        "YesNo Icon? 4"
    )
    if (result = "No")
        return

    isRunning := true
    shouldStop := false

    try {
        RunSingleScan(10, 10)  ; 默认移动到原点 (0,0)
        MsgBox("单次扫描流程已完成！", "完成", "Icon! 64")
    } catch as e {
        MsgBox("流程中断：`n" . e.Message, "错误", "Icon! 16")
    } finally {
        isRunning := false
    }
}

; Ctrl+Alt+M：多点扫描流程
^!m:: {
    global isRunning, shouldStop, ScanCountX, ScanCountY, ScanStartX, ScanStartY
    global ScanStepX, ScanStepY, AcquisitionTime, SaveDelay

    if (isRunning) {
        MsgBox("已有流程正在运行，请等待完成或按 Ctrl+Alt+X 终止", "警告", "Icon! 16")
        return
    }

    totalPoints := ScanCountX * ScanCountY
    endX := ScanStartX + (ScanCountX - 1) * ScanStepX
    endY := ScanStartY + (ScanCountY - 1) * ScanStepY
    estimatedTime := Round(totalPoints * (AcquisitionTime + SaveDelay + 2000) / 60000, 1)

    result := MsgBox(
        "即将执行多点扫描流程：`n`n扫描点数：" . totalPoints . " 个`n扫描区域：X(" . ScanStartX . "~" . endX . " mm)，Y(" . ScanStartY . "~" .
        endY . " mm)`n预计时间：" . estimatedTime . " 分钟`n`n是否继续？",
        "确认",
        "YesNo Icon? 4"
    )
    if (result = "No")
        return

    isRunning := true
    shouldStop := false

    try {
        RunMultiScan()

        if (shouldStop)
            MsgBox("扫描已手动终止！", "终止", "Icon! 48")
        else
            MsgBox("多点扫描流程已完成！", "完成", "Icon! 64")
    } catch as e {
        MsgBox("流程中断：`n" . e.Message, "错误", "Icon! 16")
    } finally {
        isRunning := false
        shouldStop := false
    }
}

; Ctrl+Alt+X：紧急停止
^!x:: {
    global isRunning, shouldStop

    if (!isRunning) {
        MsgBox("当前没有正在运行的流程", "提示", "Icon! 48")
        return
    }

    shouldStop := true
    MsgBox("已发送停止信号，流程将在当前步骤完成后终止", "终止", "Icon! 48")
}

; Ctrl+Alt+C：获取鼠标坐标（用于配置坐标）
^!c:: {
    MouseGetPos(&x, &y)
    MsgBox("当前鼠标坐标：`nX = " . x . "`nY = " . y . "`n`n请将此坐标填入脚本配置区", "鼠标坐标", "Icon! 64")
}

; ===============================
; 核心函数：单次扫描流程
; ===============================
RunSingleScan(focusX, focusY) {
    global DopplerStartX, DopplerStartY, OKX, OKY
    global AcquisitionTime, SaveDelay

    ToolTip("[1/4] 启动多普勒单次扫描...", 10, 10)

    ; === 步骤1：点击多普勒"单次扫描"按钮 ===
    Click(DopplerStartX, DopplerStartY)
    Sleep(200)

    ; === 步骤2：等待采集完成 ===
    ToolTip("[2/4] 等待多普勒采集完成（" . AcquisitionTime / 1000 . " 秒）...", 10, 10)

    ; 方案A：固定时间等待
    Sleep(AcquisitionTime)

    ; 方案B：检测完成标志（如果有的话，需根据实际情况修改）
    ; Loop 100 {
    ;     color := PixelGetColor(700, 500)  ; 检测某个状态指示灯的颜色
    ;     if (color = 0x00FF00)  ; 如果变成绿色
    ;         break
    ;     Sleep(100)
    ; }

    ; === 步骤3：保存数据 ===
    ToolTip("[3/4] 保存多普勒数据...", 10, 10)

    ; 确保保存文件夹存在
    global SaveFolder
    if (!DirExist(SaveFolder)) {
        try {
            DirCreate(SaveFolder)
        } catch {
            throw Error("无法创建保存文件夹：" . SaveFolder)
        }
    }

    ; 生成带位置编号的文件名
    fileName := "data_X" . Format("{:.2f}", focusX) . "_Y" . Format("{:.2f}", focusY) . ".txt"
    fullPath := SaveFolder . "\" . fileName

    Send("^c")                            ; Ctrl+C（复制数据）
    Sleep(100)
    Click(OKX, OKY)
    ClipWait(2)                           ; 等待剪贴板有内容（最多2秒）

    if (A_Clipboard = "") {
        throw Error("剪贴板为空，复制失败")
    }

    ; 直接将剪贴板内容写入文件（后台操作，无需文件对话框）
    FileAppend(A_Clipboard, fullPath)
    Sleep(200)

    ; === 步骤4：控制振镜移动 ===
    ToolTip("[4/4] 控制振镜移动到 (" . Format("{:.2f}", focusX) . ", " . Format("{:.2f}", focusY) . ")...", 10, 10)

    MoveGalvo(focusX, focusY)

    ToolTip()  ; 清除提示
}

; ===============================
; 核心函数：多点扫描流程（蛇形扫描）
; ===============================
RunMultiScan() {
    global ScanCountX, ScanCountY, ScanStartX, ScanStartY, ScanStepX, ScanStepY, shouldStop

    pointIndex := 0
    totalPoints := ScanCountX * ScanCountY

    ; 蛇形扫描逻辑
    loop ScanCountY {
        yIndex := A_Index - 1
        currentY := ScanStartY + yIndex * ScanStepY

        ; 奇数行从左到右，偶数行从右到左（蛇形）
        if (Mod(yIndex, 2) = 0) {
            ; 从左到右
            loop ScanCountX {
                if (shouldStop)
                    return

                xIndex := A_Index - 1
                currentX := ScanStartX + xIndex * ScanStepX
                pointIndex++

                ToolTip("扫描进度：" . pointIndex . "/" . totalPoints . "`n当前位置：(" . Format("{:.2f}", currentX) . ", " .
                Format("{:.2f}", currentY) . ")", 10, 10)

                RunSingleScan(currentX, currentY)
            }
        } else {
            ; 从右到左
            loop ScanCountX {
                if (shouldStop)
                    return

                xIndex := ScanCountX - A_Index
                currentX := ScanStartX + xIndex * ScanStepX
                pointIndex++

                ToolTip("扫描进度：" . pointIndex . "/" . totalPoints . "`n当前位置：(" . Format("{:.2f}", currentX) . ", " .
                Format("{:.2f}", currentY) . ")", 10, 10)

                RunSingleScan(currentX, currentY)
            }
        }
    }

    ToolTip()  ; 清除提示
}

; ===============================
; 底层函数：调用 MATLAB 控制振镜
; ===============================
MoveGalvo(focusX, focusY) {
    global matlabExe, SerialPort, BaudRate, FocalLength

    configFile := A_ScriptDir . "\galvo_config.txt"
    statusFile := A_ScriptDir . "\galvo_status.flag"

    ; === 1. 删除旧的状态文件 ===
    try FileDelete(statusFile)

    ; === 2. 写入配置文件 ===
    configContent := focusX . "," . focusY . "," . FocalLength . "," . SerialPort . "," . BaudRate
    try FileDelete(configFile)

    try {
        FileAppend(configContent, configFile)
    } catch {
        throw Error("无法创建配置文件 " . configFile)
    }

    ; === 3. 构造 MATLAB 命令 ===
    matlabCmd := '"' . matlabExe . '" -nosplash -nodesktop -r "move_galvo_once;"'
    sleep(500)
    ; === 4. 运行 MATLAB 脚本（阻塞等待）===
    RunWait(matlabCmd, A_ScriptDir, "Hide")

    ; === 5. 检查 MATLAB 执行结果 ===
    ; if (!FileExist(statusFile))
    fileFound := false
    loop 50 {
        if (FileExist(statusFile)) {
            fileFound := true
            break
        }
        sleep(100)
    }
    if (!fileFound)
        throw Error("MATLAB 未返回状态文件，可能卡死或脚本路径错误")

    status := ""
    loop 50 {
        try {
            status := FileRead(statusFile)
            if (status != "") {
                break
            }
        }

        sleep(100)
    }

    if (status = "") {
        throw Error("MATLAB!!!!!!!")
    }
    if (!fileFound)
        throw Error("MATLAB 未返回状态文件，可能卡死或脚本路径错误")
    if (!InStr(status, "OK")) {
        ; 读取详细错误信息
        errorMsg := StrReplace(status, "ERROR`n", "")
        throw Error("振镜移动失败：" . errorMsg)
    }

    ; === 6. 清理临时文件（可选）===
    ; try FileDelete(configFile)
    ; try FileDelete(statusFile)
}

; ===============================
; 辅助函数：显示帮助信息
; ===============================
^!h:: {
    helpText := "=== 激光扫描振镜多普勒系统 ===`n`n"
    helpText .= "热键说明：`n"
    helpText .= "  Ctrl+Alt+S  ：单次扫描`n"
    helpText .= "  Ctrl+Alt+M  ：多点扫描`n"
    helpText .= "  Ctrl+Alt+X  ：紧急停止`n"
    helpText .= "  Ctrl+Alt+C  ：获取鼠标坐标`n"
    helpText .= "  Ctrl+Alt+H  ：显示此帮助`n`n"
    helpText .= "使用步骤：`n"
    helpText .= "1. 打开多普勒软件并手动开启激光器`n"
    helpText .= "2. 按 Ctrl+Alt+C 获取按钮坐标，修改脚本配置区`n"
    helpText .= "3. 按 Ctrl+Alt+S 测试单次扫描流程`n"
    helpText .= "4. 确认无误后，按 Ctrl+Alt+M 开始多点扫描`n`n"
    helpText .= "注意事项：`n"
    helpText .= "- 扫描过程中请勿移动鼠标`n"
    helpText .= "- 确保 MATLAB 路径正确`n"
    helpText .= "- 确保串口未被占用"

    MsgBox(helpText, "帮助", "Icon! 64")
}

; ===============================
; 脚本退出清理
; ===============================
OnExit(ExitFunc)

ExitFunc(ExitReason, ExitCode) {
    ; 清理临时文件
    try FileDelete(A_ScriptDir . "\galvo_config.txt")
    try FileDelete(A_ScriptDir . "\galvo_status.flag")
}
