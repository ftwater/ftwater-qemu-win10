# Windows 10 QEMU 虚拟机管理

这个目录包含使用QEMU安装和管理Windows 10虚拟机的工具。

## 文件

- `Win10_22H2_English_x64.iso` - Windows 10安装ISO
- `manage-vm.sh` - 虚拟机管理脚本
- `win10.qcow2` - 虚拟磁盘镜像（安装过程中创建）

## 用法

使用以下命令管理虚拟机：

```bash
./manage-vm.sh [选项]
```

### 可用选项：

- `install` - 启动安装过程（首次安装使用，如需要会自动创建磁盘）
- `start` - 启动已安装的虚拟机
- `stop` - 停止运行中的虚拟机
- `destroy` - 销毁虚拟机实例（删除磁盘文件）
- `info` - 显示虚拟机信息
- `help` - 显示帮助信息

### 参数选项：

- `[实例名]` - 直接在命令后指定虚拟机实例名称（默认: default）

### 示例：

```bash
# 开始Windows 10安装（如需要会自动创建磁盘）
./manage-vm.sh install

# 为特定实例开始Windows 10安装
./manage-vm.sh install myvm

# 启动已安装的Windows 10（默认实例）
./manage-vm.sh start

# 启动特定实例
./manage-vm.sh start mywin10

# 创建和管理多个虚拟机实例
./manage-vm.sh install workvm                        # 创建名为'workvm'的工作虚拟机
./manage-vm.sh start workvm                           # 启动'workvm'实例
./manage-vm.sh stop workvm                            # 停止'workvm'实例
./manage-vm.sh info workvm                            # 查看'workvm'实例信息
./manage-vm.sh destroy workvm                         # 销毁'workvm'实例

# 查看虚拟机信息
./manage-vm.sh info
```

## 配置

脚本配置为：
- 2个CPU核心
- 4GB内存
- 每核心2线程
- 40GB虚拟磁盘空间
- 优化的IO性能和显示效果

## 系统要求

本脚本专为Ubuntu 24.04 LTS及以上版本设计和优化。

## 前置条件

在Ubuntu 24.04及以上系统上安装QEMU：

```bash
sudo apt update
sudo apt install qemu-system-x86 qemu-utils
```

如果要启用KVM硬件加速（推荐），还需要安装：
```bash
sudo apt install qemu-kvm
```

并确保你的用户在kvm组中：
```bash
sudo usermod -a -G kvm $USER
```
（需要重新登录以使组更改生效）

## 系统要求

- 操作系统: Ubuntu 24.04 LTS及以上版本
- 架构: 64位(x86_64)系统
- 推荐: 支持硬件虚拟化（VT-x/AMD-V）的CPU

## 推荐驱动

为了获得最佳性能，建议下载virtio驱动ISO并放在同一目录下：
```bash
# 下载virtio驱动 (可选但推荐)
# 可以从以下URL获取最新版本：
# https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/
wget https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso

# 或者手动访问网站选择最新版本下载
```

注意：脚本会自动检测当前目录中是否存在virtio-win.iso，如存在将自动挂载为第二张光盘。

安装完成后，可以使用 `./manage-vm.sh start` 启动虚拟机。# ftwater-qemu-win10
