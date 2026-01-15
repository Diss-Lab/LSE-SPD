% ===============================
% move_galvo_once.m
% 工程级串口控制脚本（单次振镜移动）
% MATLAB R2014a 兼容
% ===============================
% 
% 功能：读取配置文件，控制振镜移动一次，写入状态文件后退出
% 调用：不需要参数，由 AHK 通过 RunWait 调用
% 
% 输入文件：galvo_config.txt（格式：focusX,focusY,focalLength,serialPort,baudRate）
% 输出文件：galvo_status.flag（内容：OK 或 ERROR + 错误信息）
% ===============================

statusFile = 'galvo_status.flag';
configFile = 'galvo_config.txt';
serialObj = [];
statusFid = -1;

try
    % -------- 1. 读取配置文件 --------
    if ~exist(configFile, 'file')
        error('配置文件 %s 不存在', configFile);
    end
    
    configFid = fopen(configFile, 'r');
    configLine = fgetl(configFid);
    fclose(configFid);
    
    % 解析配置：focusX,focusY,focalLength,serialPort,baudRate
    configParts = strsplit(configLine, ',');
    if length(configParts) < 5
        error('配置文件格式错误，应为：focusX,focusY,focalLength,serialPort,baudRate');
    end
    
    focusX = str2double(configParts{1});
    focusY = str2double(configParts{2});
    focalLength = str2double(configParts{3});
    serialPort = strtrim(configParts{4});
    baudRate = str2double(configParts{5});
    
    fprintf('读取配置：X=%.2f mm, Y=%.2f mm, 焦距=%.0f mm, 串口=%s, 波特率=%d\n', ...
            focusX, focusY, focalLength, serialPort, baudRate);
    
    % -------- 2. 计算偏转角度 --------
    angleX_rad = atan(focusX / focalLength) / 2;  % 弧度，除以2
    angleY_rad = atan(focusY / focalLength) / 2;
    angleX_deg = angleX_rad * 180 / pi;           % 转为角度
    angleY_deg = angleY_rad * 180 / pi;
    
    % 角度映射函数（-11°~11° → 16384~49152）
    angleX_deg = max(min(angleX_deg, 11), -11);   % 限幅
    angleY_deg = max(min(angleY_deg, 11), -11);
    
    mappedX = uint16(round((angleX_deg + 11) * 32768 / 22 + 16384));
    mappedY = uint16(round((angleY_deg + 11) * 32768 / 22 + 16384));
    
    % -------- 3. 打开串口（必须有 Timeout）--------
    serialObj = serial(serialPort, 'BaudRate', baudRate);
    set(serialObj, 'Timeout', 2);  % 2秒超时，防止死等
    fopen(serialObj);
    
    fprintf('串口 %s 打开成功\n', serialPort);
    
    % -------- 4. 构造数据包 --------
    data = zeros(1, 15, 'uint8');
    data(1) = hex2dec('55');    % 包头1
    data(2) = hex2dec('55');    % 包头2
    data(3) = uint8(bitshift(mappedX, -8));    % X高字节
    data(4) = uint8(bitand(mappedX, 255));     % X低字节
    data(5) = uint8(bitshift(mappedY, -8));    % Y高字节
    data(6) = uint8(bitand(mappedY, 255));     % Y低字节
    data(7:14) = hex2dec('00');               % 填充字节
    data(15) = hex2dec('55');                 % 包尾
    
    % -------- 5. 发送数据 --------
    fwrite(serialObj, data, 'uint8');
    
    % 计算电压（用于显示）
    voltageX = (double(mappedX) / 65535) * 20 - 10;
    voltageY = (double(mappedY) / 65535) * 20 - 10;
    
    fprintf('振镜已偏转到聚焦点：X=%.2f mm, Y=%.2f mm\n', focusX, focusY);
    fprintf('对应的偏转角度：X=%.2f°, Y=%.2f°\n', angleX_deg, angleY_deg);
    fprintf('对应的电压值：X=%.2f V, Y=%.2f V\n', voltageX, voltageY);
    
    % -------- 6. （可选）等待振镜到位确认 --------
    % 如果振镜控制器有反馈，在此读取
    % response = fscanf(serialObj);
    % fprintf('振镜反馈：%s\n', response);
    
    % -------- 7. 正常完成标志 --------
    statusFid = fopen(statusFile, 'w');
    fprintf(statusFid, 'OK');
    fclose(statusFid);
    statusFid = -1;
    
    fprintf('✓ 振镜移动成功，状态已写入 %s\n', statusFile);
    
catch ME
    % -------- 捕获异常并记录 --------
    fprintf('✗ 发生错误: %s\n', ME.message);
    statusFid = fopen(statusFile, 'w');
    fprintf(statusFid, 'ERROR\n%s', ME.message);
    fclose(statusFid);
    statusFid = -1;
    
end

% -------- 8. 资源清理（极其重要，防止串口占用）--------
if ~isempty(serialObj)
    try
        fclose(serialObj);
        fprintf('串口已关闭\n');
    catch
        % 忽略关闭错误
    end
    try
        delete(serialObj);
        fprintf('串口对象已删除\n');
    catch
        % 忽略删除错误
    end
    clear serialObj
end

if statusFid ~= -1
    fclose(statusFid);
end

% -------- 9. 显式退出 MATLAB（必须有，否则 AHK 会一直等待）--------
exit
