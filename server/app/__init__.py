"""零知识同步服务：只保存密文信封，不接触任何明文。

服务端能看到的全部信息：记录 ID、密文、nonce、schema 版本、
客户端时间戳、设备 ID 与删除标记。标题、备注、提醒规则永远以
AES-256-GCM 密文形式落盘，密钥只存在于客户端。
"""

__all__ = ["create_app"]

from .main import create_app
