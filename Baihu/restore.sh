#!/bin/bash

# 设置Playwright环境 使用chrome
# python -m pip install playwright
# python -m playwright install-deps
# python -m playwright install chrome
# 弃用Playwright改用cloakbrowser
python -m pip install cloakbrowser
python -m cloakbrowser install
python -m cloakbrowser info
python -m playwright install-deps
# 创建虚拟显示环境 如需调用export DISPLAY=:99
Xvfb :99 -screen 0 1920x1080x24 &

npm install pm2 -g
# 开启白虎服务
pm2 start "./baihu server" --name baihu

echo "10秒后开始恢复任务..."
sleep 10

# 从日志中获取密码
echo "======================从日志中获取密码========================"
DEFAULT_PASSWORD=$(tail -n 100 ~/.pm2/logs/baihu-out.log \
    | grep -oP '密\s*码:\s*\K[^,[:space:]]+' \
    | tail -n 1)

echo "默认用户名: admin"
# echo "默认密码: $DEFAULT_PASSWORD"

echo "============重置密码==============="
# 获取登陆响应Token
BHToken=$(
curl -c cookies.txt -s -D - -o /dev/null \
  'http://localhost:8052/api/v1/auth/login' \
  -H 'content-type: application/json' \
  --data-raw "{\"username\":\"admin\",\"password\":\"$DEFAULT_PASSWORD\"}" \
| awk -F'[=;]' '/Set-Cookie: BHToken=/{print $2}'
)

sleep 1

RESET_RESPONSE=$(
  curl -b cookies.txt 'http://localhost:8052/api/v1/settings/password' \
  -H 'content-type: application/json' \
  --data-raw "{\"old_password\":\"$DEFAULT_PASSWORD\",\"new_password\":\"$ADMIN_PASSWORD\"}"
)

echo "======================写入rclone配置========================"

# -------------------- 修改部分: 检查 RCLONE_CONF 是否存在 --------------------
if [ -z "$RCLONE_CONF" ]; then
  echo "没有检测到Rclone配置，跳过相关操作"   # 如果没有RCLONE_CONF，跳过rclone相关操作
else
  echo "$RCLONE_CONF" > ~/.config/rclone/rclone.conf

  echo "##########同步备份############"
  # 为了防止不存在备份目录报错直接执行创建命令，如果存在也不会受影响
  rclone mkdir $REMOTE_FOLDER
  
  # 使用 rclone ls 命令列出文件夹内容，将输出和错误分别捕获
  OUTPUT=$(rclone ls "$REMOTE_FOLDER" 2>&1)
  EXIT_CODE=$?
  
  # 判断退出状态码
  if [ $EXIT_CODE -eq 0 ]; then
    # rclone 命令成功执行，检查文件夹是否为空
    if [ -z "$OUTPUT" ]; then
      # 为空不处理
      echo "初次安装"
    else
      # 备份和恢复逻辑
      mkdir /app/backup_tmp
      latest_file=$(rclone lsjson $REMOTE_FOLDER | jq -r 'sort_by(.ModTime) | last | .Path')
      rclone copy $REMOTE_FOLDER/$latest_file /app/backup_tmp
      ./baihu restore /app/backup_tmp/$latest_file
      rm -rf /app/backup_tmp
      pm2 restart baihu
    fi
  elif [[ "$OUTPUT" == *"directory not found"* ]]; then
    echo "错误：文件夹不存在"
  else
    echo "错误：$OUTPUT"
  fi
fi
# -------------------- 修改部分结束 --------------------

# 确保容器不会在完成后停止运行
echo "容器将继续运行..."
tail -f /dev/null  # 保持容器运行，不退出
