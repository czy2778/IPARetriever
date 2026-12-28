# ipa-requests

客户端把请求 JSON 提交到 `cells/`，macOS runner 处理后把结果写到 `results/`。

## 请求格式 `cells/<request-id>.json`

```json
{
  "id": "A1B2C3D4",
  "query": "414478124",
  "country": "cn",
  "createdAt": "2026-12-28T12:00:00Z"
}
```

- `query`：App Store 链接、纯数字 trackId、bundleId 或应用名关键词。
- `country`：App Store 地区，默认 `cn`。

## 结果格式 `results/<request-id>.json`

```json
{
  "id": "A1B2C3D4",
  "status": "succeeded",
  "appName": "微信",
  "bundleId": "com.tencent.xin",
  "version": "8.0.81",
  "fileName": "WeChat-8.0.81.ipa",
  "size": 1035009024,
  "sha256": "…",
  "releaseUrl": "https://github.com/OWNER/REPO/releases/download/ipa-.../....ipa",
  "source": "official-appstore",
  "finishedAt": "2026-12-28T12:05:00Z"
}
```

失败时 `status` 为 `failed`，并带 `error` 字段。
