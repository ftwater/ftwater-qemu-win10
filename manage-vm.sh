#!/bin/bash

# Windows 10 VM 管理脚本
# 功能：创建、启动、管理Windows 10虚拟机
# 配置：2核，4GB内存，2线程，40GB磁盘
# 优化：IO性能和显示效果

set -e  # 出错时退出

# 默认配置（可配置但不接受命令行参数）
DEFAULT_ISO_FILE="Win10_22H2_English_x64.iso"
DEFAULT_DISK_SIZE="40G"
DEFAULT_RAM="4G"
DEFAULT_CPU_CORES="2"
DEFAULT_THREADS="2"

# 配置变量
ISO_FILE="$DEFAULT_ISO_FILE"
DISK_SIZE="$DEFAULT_DISK_SIZE"
RAM="$DEFAULT_RAM"
CPU_CORES="$DEFAULT_CPU_CORES"
THREADS="$DEFAULT_THREADS"

# 默认实例名和相关路径
INSTANCE_NAME="default"
DISK_IMAGE="${INSTANCE_NAME}.qcow2"
VM_PID_FILE="${INSTANCE_NAME}_vm.pid"

# 检测是否安装了qemu-img
check_dependencies() {
    local missing_packages=()

    if ! command -v qemu-system-x86_64 &> /dev/null; then
        missing_packages+=("qemu-system-x86 (通常包含在 qemu-system-x86 包中)")
    fi

    if ! command -v qemu-img &> /dev/null; then
        missing_packages+=("qemu-img (通常包含在 qemu-utils 包中)")
    fi

    # 检查系统架构
    local arch=$(uname -m)
    if [[ "$arch" != "x86_64" ]]; then
        echo "警告: 此脚本为64位系统设计，当前系统架构: $arch"
        # 仍继续执行，但提醒用户
    fi

    # 检查是否在Ubuntu 24.04或更高版本上
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        if [ "$NAME" = "Ubuntu" ]; then
            # 提取版本号的主要部分
            ubuntu_version=$(echo $VERSION_ID | cut -d. -f1)
            if [ "$ubuntu_version" -lt 24 ]; then
                echo "错误: 此脚本仅支持Ubuntu 24.04 LTS及以上版本"
                echo "当前系统版本: $PRETTY_NAME"
                exit 1
            fi
        else
            echo "错误: 此脚本仅支持Ubuntu 24.04 LTS及以上版本"
            echo "当前系统: $PRETTY_NAME"
            exit 1
        fi
    fi

    if [ ${#missing_packages[@]} -ne 0 ]; then
        echo "错误: 以下必需的程序未找到:"
        for pkg in "${missing_packages[@]}"; do
            echo "  - $pkg"
        done
        echo ""
        echo "系统架构: $arch"
        echo "请在Ubuntu 24.04 LTS及以上64位版本上安装相应的包："
        echo "  sudo apt update"
        echo "  sudo apt install qemu-system-x86 qemu-utils"
        if [[ "$arch" == "x86_64" ]]; then
            echo "  # 推荐同时安装KVM支持以获得最佳性能:"
            echo "  sudo apt install qemu-kvm"
            echo "  sudo usermod -a -G kvm \$USER"
        fi
        echo ""
        exit 1
    fi
}

# 显示使用帮助
show_help() {
    echo "Windows 10 VM 管理脚本"
    echo "======================"
    echo "用法: $0 [命令] [实例名]"
    echo ""
    echo "命令:"
    echo "  install        启动安装（首次安装使用，如需要会自动创建磁盘）"
    echo "  start          启动已安装的虚拟机"
    echo "  stop           停止运行中的虚拟机"
    echo "  destroy        销毁虚拟机实例（删除磁盘文件）"
    echo "  info           显示虚拟机信息"
    echo "  help           显示此帮助信息"
    echo ""
    echo "参数:"
    echo "  [实例名]       虚拟机实例名称 (默认: default)"
    echo ""
    echo "配置:"
    echo "  - 内存: $RAM"
    echo "  - CPU核心: $CPU_CORES"
    echo "  - 线程数: $THREADS"
    echo "  - 磁盘大小: $DISK_SIZE"
    echo "  - ISO文件: $ISO_FILE"
    echo "  - 音频: 已禁用（避免音频驱动问题）"
    echo "  - Virtio驱动: 如存在virtio-win.iso将自动挂载"
    echo ""
    echo "示例:"
    echo "  $0 install                                    # 启动安装过程（默认实例）"
    echo "  $0 install myvm                               # 为实例'myvm'启动安装"
    echo "  $0 start                                      # 启动默认实例"
    echo "  $0 start mywin10                              # 启动名为'mywin10'的实例"
    echo "  $0 stop mywin10                               # 停止名为'mywin10'的实例"
    echo "  $0 destroy mywin10                            # 销毁名为'mywin10'的实例"
    echo "  $0 info workvm                                # 查看'workvm'实例信息"
    echo "  $0 info                                       # 查看默认实例信息"
}

# 内联磁盘创建逻辑（在start_install函数中处理）

# 显示虚拟机信息
show_info() {
    echo "Windows 10 VM 信息"
    echo "=================="
    echo "实例名称: $INSTANCE_NAME"
    echo "配置参数:"
    echo "  - 内存: $RAM"
    echo "  - CPU核心: $CPU_CORES"
    echo "  - 线程数: $THREADS"
    echo "  - 磁盘大小: $DISK_SIZE"
    echo "  - 磁盘镜像: $DISK_IMAGE"
    echo ""

    if [ -f "$ISO_FILE" ]; then
        echo "ISO文件: $ISO_FILE (存在)"
        ls -lh "$ISO_FILE"
    else
        echo "ISO文件: $ISO_FILE (未找到)"
    fi
    echo ""

    if [ -f "$DISK_IMAGE" ]; then
        echo "磁盘镜像: $DISK_IMAGE (存在)"
        ls -lh "$DISK_IMAGE"
        echo ""
        qemu-img info "$DISK_IMAGE"
    else
        echo "磁盘镜像: $DISK_IMAGE (未创建)"
    fi
    echo ""

    if is_vm_running; then
        local pid=$(cat "$VM_PID_FILE")
        echo "状态: 虚拟机正在运行"
        echo "PID: $pid"
        ps -p $pid -o pid,ppid,cmd,etime,pcpu,pmem 2>/dev/null || echo "进程状态: 无法获取详细信息"
    else
        echo "状态: 虚拟机未运行"
    fi
}

# 启动安装模式（带ISO）
start_install() {
    # 检查ISO文件
    if [ ! -f "$ISO_FILE" ]; then
        echo "错误: 未找到ISO文件 $ISO_FILE !"
        echo "请确保ISO文件存在于当前目录。"
        exit 1
    fi

    # 检查并创建磁盘镜像
    if [ ! -f "$DISK_IMAGE" ]; then
        echo "磁盘镜像不存在，正在创建..."
        echo "创建磁盘镜像: $DISK_IMAGE 大小: $DISK_SIZE"
        qemu-img create -f qcow2 "$DISK_IMAGE" "$DISK_SIZE"
        echo "磁盘镜像创建完成。"
    else
        echo "警告: 磁盘镜像 $DISK_IMAGE 已存在"
        read -p "是否使用现有磁盘? (Y/n): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Nn]$ ]]; then
            read -p "是否覆盖现有磁盘? 这将删除所有数据! (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                rm "$DISK_IMAGE"
                echo "创建磁盘镜像: $DISK_IMAGE 大小: $DISK_SIZE"
                qemu-img create -f qcow2 "$DISK_IMAGE" "$DISK_SIZE"
                echo "磁盘镜像创建完成。"
            else
                echo "操作已取消。"
                exit 1
            fi
        fi
    fi

    echo ""
    echo "启动QEMU进行Windows 10安装..."
    echo "配置: $CPU_CORES核CPU, $RAM内存, $DISK_SIZE磁盘"
    echo "虚拟机实例: $INSTANCE_NAME"
    echo "请在QEMU窗口中继续Windows 10安装。"
    echo ""

    # 检查KVM是否可用
    if [ ! -e /dev/kvm ] || ! (groups $USER | grep -q kvm || [ "$(ls -l /dev/kvm | grep $USER)" ] 2>/dev/null); then
        echo "错误: KVM硬件加速不可用"
        echo "请按以下步骤启用KVM加速："
        echo "  1. 安装qemu-kvm包: sudo apt install qemu-kvm"
        echo "  2. 将用户添加到kvm组: sudo usermod -a -G kvm \$USER"
        echo "  3. 重新登录以使组更改生效"
        echo "  4. 确保CPU支持虚拟化并在BIOS中启用"
        echo ""
        exit 1
    else
        echo "使用KVM硬件加速"
    fi

    # 检查是否有virtio驱动ISO
    local virtio_iso_option=""
    if [ -f "virtio-win.iso" ]; then
        # 使用额外的cdrom设备，确保与Windows ISO不冲突
        # 指定为只读模式以避免格式检测警告
        virtio_iso_option="-drive id=drive1,if=none,format=raw,readonly=on,file=virtio-win.iso -device ide-cd,bus=ide.1,unit=0,drive=drive1"
    fi

    # 启动QEMU - 优化版配置并记录PID
    qemu-system-x86_64 \
        -machine type=q35,accel=kvm,hpet=off \
        -cpu host \
        -smp cores=$CPU_CORES,threads=$THREADS \
        -m $RAM \
        -vga std \
        -display gtk \
        -drive file="$DISK_IMAGE",if=virtio,cache=writeback,aio=threads,format=qcow2 \
        -cdrom "$ISO_FILE" \
        -boot d \
        $virtio_iso_option \
        -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
        -device usb-ehci -device usb-tablet \
        -device qemu-xhci \
        -device usb-kbd \
        -rtc base=localtime,clock=host \
        -device intel-hda \
        -device hda-duplex,audiodev=audio0 \
        -global kvm-pit.lost_tick_policy=discard \
        -nodefaults \
        -audiodev none,id=audio0 &

    local qemu_pid=$!
    echo $qemu_pid > "$VM_PID_FILE"
    echo "QEMU已启动，PID: $qemu_pid，实例: $INSTANCE_NAME"
    echo "PID文件已保存到: $VM_PID_FILE"

    # 等待进程结束
    wait $qemu_pid
    rm -f "$VM_PID_FILE"  # 进程结束后清理PID文件
}

# 启动已安装的系统（不带ISO）
start_vm() {
    if [ ! -f "$DISK_IMAGE" ]; then
        echo "错误: 未找到磁盘镜像 $DISK_IMAGE !"
        echo "请先运行 '$0 install' 开始安装。"
        exit 1
    fi

    # 检查是否已经有实例在运行
    if is_vm_running; then
        echo "警告: 虚拟机实例 '$INSTANCE_NAME' 已在运行！"
        local pid=$(cat "$VM_PID_FILE")
        echo "PID: $pid"
        read -p "是否要继续启动另一个实例? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            echo "操作已取消。"
            exit 1
        fi
    fi

    echo ""
    echo "启动QEMU Windows 10虚拟机..."
    echo "配置: $CPU_CORES核CPU, $RAM内存, $DISK_SIZE磁盘"
    echo "虚拟机实例: $INSTANCE_NAME"
    echo "正在启动虚拟机..."
    echo ""

    # 检查KVM是否可用
    if [ ! -e /dev/kvm ] || ! (groups $USER | grep -q kvm || [ "$(ls -l /dev/kvm | grep $USER)" ] 2>/dev/null); then
        echo "错误: KVM硬件加速不可用"
        echo "请按以下步骤启用KVM加速："
        echo "  1. 安装qemu-kvm包: sudo apt install qemu-kvm"
        echo "  2. 将用户添加到kvm组: sudo usermod -a -G kvm \$USER"
        echo "  3. 重新登录以使组更改生效"
        echo "  4. 确保CPU支持虚拟化并在BIOS中启用"
        echo ""
        exit 1
    else
        echo "使用KVM硬件加速"
    fi

    # 检查是否有virtio驱动ISO
    local virtio_iso_option=""
    if [ -f "virtio-win.iso" ]; then
        # 使用额外的cdrom设备，确保与Windows ISO不冲突
        # 指定为只读模式以避免格式检测警告
        virtio_iso_option="-drive id=drive1,if=none,format=raw,readonly=on,file=virtio-win.iso -device ide-cd,bus=ide.1,unit=0,drive=drive1"
    fi

    # 启动QEMU - 优化版配置（无ISO）并记录PID
    qemu-system-x86_64 \
        -machine type=q35,accel=kvm,hpet=off \
        -cpu host \
        -smp cores=$CPU_CORES,threads=$THREADS \
        -m $RAM \
        -vga std \
        -display gtk \
        -drive file="$DISK_IMAGE",if=virtio,cache=writeback,aio=threads,format=qcow2 \
        $virtio_iso_option \
        -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
        -device usb-ehci -device usb-tablet \
        -device qemu-xhci \
        -device usb-kbd \
        -rtc base=localtime,clock=host \
        -device intel-hda \
        -device hda-duplex,audiodev=audio0 \
        -global kvm-pit.lost_tick_policy=discard \
        -nodefaults \
        -audiodev none,id=audio0 &

    local qemu_pid=$!
    echo $qemu_pid > "$VM_PID_FILE"
    echo "QEMU已启动，PID: $qemu_pid，实例: $INSTANCE_NAME"
    echo "PID文件已保存到: $VM_PID_FILE"

    # 等待进程结束
    wait $qemu_pid
    rm -f "$VM_PID_FILE"  # 进程结束后清理PID文件
}

# 解析命令行参数
parse_arguments() {
    COMMAND="${1:-help}"
    local instance_name_param="${2:-default}"

    # 检查命令是否有效
    case "$COMMAND" in
        install|start|stop|destroy|info|help)
            # 有效命令，检查是否提供了实例名
            if [[ -n "$instance_name_param" && ! "$instance_name_param" =~ ^- ]]; then
                INSTANCE_NAME="$instance_name_param"
            else
                INSTANCE_NAME="default"
            fi
            ;;
        *)
            # 如果第一个参数不是命令，则可能是实例名，命令默认为info
            if [[ -n "$COMMAND" && ! "$COMMAND" =~ ^- ]]; then
                INSTANCE_NAME="$COMMAND"
                COMMAND="info"
            else
                # 如果是选项，则输出帮助
                COMMAND="help"
            fi
            ;;
    esac

    # 更新相关文件路径以支持实例隔离
    DISK_IMAGE="${INSTANCE_NAME}.qcow2"
    VM_PID_FILE="${INSTANCE_NAME}_vm.pid"
}

# 检查虚拟机是否正在运行
is_vm_running() {
    if [ -f "$VM_PID_FILE" ]; then
        local pid=$(cat "$VM_PID_FILE")
        if ps -p $pid > /dev/null 2>&1; then
            return 0
        else
            # PID文件存在但进程不存在，清理PID文件
            rm -f "$VM_PID_FILE"
            return 1
        fi
    else
        return 1
    fi
}

# 停止虚拟机
stop_vm() {
    if is_vm_running; then
        local pid=$(cat "$VM_PID_FILE")
        echo "正在停止虚拟机实例 '$INSTANCE_NAME' (PID: $pid)..."
        kill $pid
        rm -f "$VM_PID_FILE"
        echo "虚拟机已停止。"
    else
        echo "虚拟机实例 '$INSTANCE_NAME' 当前未运行。"
    fi
}

# 销毁虚拟机实例（删除磁盘文件）
destroy_vm() {
    echo "警告: 此操作将永久删除虚拟机实例 '$INSTANCE_NAME' 及其所有数据！"
    read -p "是否继续? 这将删除 $DISK_IMAGE 文件 (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        stop_vm  # 先停止如果正在运行

        if [ -f "$DISK_IMAGE" ]; then
            rm -f "$DISK_IMAGE"
            echo "虚拟机实例 '$INSTANCE_NAME' 已被销毁。"
        else
            echo "磁盘文件 $DISK_IMAGE 不存在。"
        fi
    else
        echo "操作已取消。"
    fi
}

# 主函数
main() {
    COMMAND=""
    parse_arguments "$@"

    # 确保至少提供了一个命令
    if [ -z "$COMMAND" ]; then
        COMMAND="help"
    fi

    # 只对需要实际执行操作的命令检查依赖
    case "$COMMAND" in
        "start"|"install"|"stop"|"destroy"|"info")
            check_dependencies
            ;;
        *)
            # help命令不需要检查依赖
            ;;
    esac

    case "$COMMAND" in
        "start")
            start_vm
            ;;
        "install")
            start_install
            ;;
        "stop")
            stop_vm
            ;;
        "destroy")
            destroy_vm
            ;;
        "info")
            show_info
            ;;
        "help"|*)
            show_help
            ;;
    esac
}

# 执行主函数
main "$@"