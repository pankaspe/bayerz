# Laptop: machine specs (Fedora COSMIC, round 1, 2026-12-15)

HP Pavilion 14, the second test machine. Read on the machine, not copied from the instructions.

| | |
|---|---|
| OS | Fedora Linux 45 (COSMIC), `RELEASE_TYPE=stable` |
| Kernel | 7.3.8-300.fc45.x86_64 |
| CPU | Intel Core i3-8145U @ 2.10 GHz, 2 cores / 4 threads, 400–3900 MHz, driver `intel_pstate` |
| RAM | 3.7 GiB total (shared with the GPU), swap 3.7 GiB on zram |
| Disk | LITEON CV8-8E128-HP, 119.2 GB SSD (ROTA 0), btrfs for `/` and `/home` |
| GPU | Intel WhiskeyLake-U GT2 [UHD Graphics 620], PCI 00:02.0, device 0x3ea0, kernel driver i915 |
| Vulkan | instance 1.4.363; GPU0 Intel(R) UHD Graphics 620 (WHL GT2), API 1.4.354, Mesa 26.2.8, `DRIVER_ID_INTEL_OPEN_SOURCE_MESA`, conformance 1.4.0.0; GPU1 llvmpipe (LLVM 23.1.5, 256 bits) |
| Packages | mesa-vulkan-drivers-26.2.8-1.fc45, vulkan-loader-1.4.363.0-1.fc45 |
| i915 rcs0 | `preempt_timeout_ms` 640, `heartbeat_interval_ms` 2500, `timeslice_duration_ms` 1 |
| Power | `tuned-ppd` (power-profiles-daemon not installed, so no `powerprofilesctl`); on mains (ADP1 online) |
| Governor | `powersave` (balanced) at the start; `performance` (profile performance = tuned `throughput-performance`, EPP `performance`) for every timed step |
| Session | `wayland COSMIC wayland-1` |
| Screen | eDP-1, AU Optronics 0x403D, 310 × 170 mm, 1920 × 1080 @ 60.049 Hz (also 40.033 Hz); logical 1745 × 982, i.e. fractional scale ≈ 1.10 (wl_output reports integer scale 2) |
| Zig | 0.17.1, `~/.local/opt/zig-x86_64-linux-0.17.1` (already installed; tarball gone, sha256 not checked) |
| Bayerz | 0.11.40, `v0.11.40-1-g1e86c7f`, HEAD 1e86c7fe0fa778fd887e61267f5ffd9e0913925f |

`vulkaninfo --summary` also prints, before anything else:

```
WARNING: [Loader Message] Code 0 : ICD for selected physical device does not export vkGetPhysicalDeviceDisplayPropertiesKHR!
WARNING: [Loader Message] Code 0 : ICD for selected physical device does not export vkGetPhysicalDeviceDisplayPlanePropertiesKHR!
```

## Wayland globals (`wayland-info | grep ^interface | sort`)

```
cosmic_a11y_manager_v1 2 · cosmic_corner_radius_manager_v1 2 · cosmic_session_lock_layer_manager_v1 1
ext_background_effect_manager_v1 1 · ext_data_control_manager_v1 1
ext_foreign_toplevel_image_capture_source_manager_v1 1 · ext_foreign_toplevel_list_v1 1
ext_idle_notifier_v1 2 · ext_image_copy_capture_manager_v1 1 · ext_output_image_capture_source_manager_v1 1
ext_session_lock_manager_v1 1 · ext_workspace_manager_v1 1 · org_kde_kwin_server_decoration_manager 1
wl_compositor 5 · wl_data_device_manager 3 · wl_drm 2 · wl_fixes 1 · wl_output 4 · wl_seat 9 · wl_shm 2
wl_subcompositor 1 · wp_alpha_modifier_v1 1 · wp_cursor_shape_manager_v1 2 · wp_drm_lease_device_v1 1
wp_fractional_scale_manager_v1 1 · wp_linux_drm_syncobj_manager_v1 1 · wp_pointer_warp_v1 1
wp_presentation 2 · wp_security_context_manager_v1 1 · wp_single_pixel_buffer_manager_v1 1
wp_viewporter 1 · xdg_activation_v1 1 · xdg_wm_base 7 · xdg_wm_dialog_v1 1
zcosmic_keyboard_layout_manager_v1 1 · zcosmic_output_manager_v1 3 · zcosmic_overlap_notify_v1 1
zcosmic_toplevel_info_v1 3 · zcosmic_toplevel_manager_v1 4
zcosmic_workspace_image_capture_source_manager_v1 1 · zcosmic_workspace_manager_v2 2
zwlr_data_control_manager_v1 2 · zwlr_layer_shell_v1 5 · zwlr_output_manager_v1 4
zwlr_output_power_manager_v1 1 · zwp_idle_inhibit_manager_v1 1 · zwp_input_method_manager_v2 1
zwp_keyboard_shortcuts_inhibit_manager_v1 1 · zwp_linux_dmabuf_v1 6 · zwp_pointer_constraints_v1 1
zwp_pointer_gestures_v1 3 · zwp_primary_selection_device_manager_v1 1 · zwp_relative_pointer_manager_v1 1
zwp_tablet_manager_v2 1 · zwp_text_input_manager_v3 1 · zwp_virtual_keyboard_manager_v1 1
zxdg_decoration_manager_v1 1 · zxdg_exporter_v2 1 · zxdg_importer_v2 1 · zxdg_output_manager_v1 3
```

(name, version; the raw list is in the report's Machine section.)
