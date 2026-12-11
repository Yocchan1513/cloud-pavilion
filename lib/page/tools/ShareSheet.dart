import 'package:flutter/material.dart';
import 'package:cloudpavilion/config/AppTheme.dart';
import 'package:cloudpavilion/config/AppWidgets.dart';

/// 分享参数（有效期 / 访问密码 / 下载后自动过期）
class ShareParams {
  final int? expireSeconds;
  final String password;
  final int? remainDownloads;
  const ShareParams(
      {this.expireSeconds, this.password = '', this.remainDownloads});
}

/// 创建分享参数弹窗（存储页批量分享、预览页快捷分享共用）
Future<ShareParams?> showShareDialog(BuildContext context, String fileName) {
  return showDialog<ShareParams>(
    context: context,
    builder: (ctx) {
      int? expireSeconds;
      bool autoExpire = false;
      final passwordController = TextEditingController();
      final remainController = TextEditingController();
      return StatefulBuilder(
        builder: (ctx, setState) => AppDialogCard(
          header: Text(
            '共有リンクを作成',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 分享对象（统一小字说明，突出文件名）
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.insert_drive_file_outlined,
                          size: 16, color: AppColors.ink3),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5, color: AppColors.ink2),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: null,
                  decoration: appFieldDecoration('有効期限', hint: '無期限'),
                  items: const [
                    DropdownMenuItem<int?>(value: null, child: Text('無期限')),
                    DropdownMenuItem<int?>(value: 86400, child: Text('1日')),
                    DropdownMenuItem<int?>(
                        value: 604800, child: Text('7日')),
                    DropdownMenuItem<int?>(
                        value: 2592000, child: Text('30日')),
                  ],
                  onChanged: (v) => setState(() => expireSeconds = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passwordController,
                  decoration: appFieldDecoration('パスワード', hint: '空欄の場合はパスワードなしで共有'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text('ダウンロード回数で期限切れにする',
                          style: TextStyle(
                              fontSize: 14, color: AppColors.ink)),
                    ),
                    Switch(
                      value: autoExpire,
                      activeTrackColor: AppColors.primary,
                      onChanged: (v) => setState(() => autoExpire = v),
                    ),
                  ],
                ),
                if (autoExpire) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: remainController,
                    keyboardType: TextInputType.number,
                    decoration: appFieldDecoration('ダウンロード回数', hint: 'この回数に達すると無効になります'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            AppDialogButton(
              label: 'キャンセル',
              onPressed: () => Navigator.pop(ctx),
            ),
            AppDialogButton(
              label: '作成',
              primary: true,
              onPressed: () => Navigator.pop(
                ctx,
                ShareParams(
                  expireSeconds: expireSeconds,
                  password: passwordController.text.trim(),
                  remainDownloads: autoExpire
                      ? int.tryParse(remainController.text.trim())
                      : null,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
