# iOSNetHelper

Dopamine rootless 插件, 用来在开启了 AP 隔离、但没有 ACL 的校园网里, 强制把同一网段的访问交给网关转发.

适配范围: A10-A15 (`arm64` / `arm64e`), iOS 16 与 17.

## 原理

同一网段默认走二层直连. AP 隔离会丢掉客户端之间的帧. 本插件删除直连路由, 并添加:

```text
10.30.0.0/16 -> 10.30.0.1
```

效果与电脑上的 `route add ... 10.30.0.1` 相同. 对端设备也需要做同样的强制路由.

## 安装

1. 确认设备已使用 Dopamine 越狱, 并安装 rootless 版 PreferenceLoader.
2. 用 Sileo 或 Filza 安装 `Publish` 目录中的 `iphoneos-arm64` deb.
3. 打开 设置 -> iOSNetHelper, 按校园网参数启用.

默认参数:

- 目标网段: `10.30.0.0`
- 前缀长度: `16`
- 网关: `10.30.0.1`
- 接口: `en0`

插件默认关闭. 打开开关后, 后台守护进程会在 Wi-Fi 重连或 DHCP 更新后重新写入路由.

## 目录

- `Src`: 插件源码
- `Ref`: 本地参考用的 ellekit 与 PreferenceLoader 源码, 不纳入 git 追踪
- `Publish`: GitHub Actions 云编译产物

## 编译

本仓库使用 GitHub Actions 在 macOS runner 上通过 Theos 编译 rootless 包, 不在本地编译.
