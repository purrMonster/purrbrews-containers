"""End-to-end check of the purrbrews Ecovacs login2 stopgap inside Home Assistant.

Runs Home Assistant's real Ecovacs config flow with the *real* vendored
authenticator (`_deebot_auth.py`); only Ecovacs' HTTP API and the MQTT check
are faked. HA's own Ecovacs tests mock the authenticator away, so they can't
show this.

It needs Home Assistant's test harness at the release the integration was
taken from (2026.11.2), with `ecovacs/` from this folder copied over
`homeassistant/components/ecovacs` in that environment, and this file in
`tests/components/ecovacs/`. README.md, "Checking it", has the commands.
"""

import base64
import re
from typing import Any
from unittest.mock import AsyncMock, patch

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa
import orjson
import pytest
from yarl import URL

from homeassistant.components.ecovacs.const import (
    CONF_ACCOUNT_CREDENTIALS,
    CONF_VERIFICATION_CODE,
    DOMAIN,
)
from homeassistant.config_entries import SOURCE_USER
from homeassistant.const import CONF_COUNTRY, CONF_PASSWORD, CONF_USERNAME
from homeassistant.core import HomeAssistant
from homeassistant.data_entry_flow import FlowResultType

from pytest_homeassistant.test_util.aiohttp import AiohttpClientMocker

from .const import CLOUD_DEVICE_ID

_EMAIL = "someone@example.com"
_PASSWORD = "p@ss+word/="  # noqa: S105


@pytest.fixture(scope="module")
def private_key() -> rsa.RSAPrivateKey:
    """Ecovacs' key pair, as far as this test is concerned."""
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


def _decrypt(private_key: rsa.RSAPrivateKey, url: URL, name: str) -> str:
    return private_key.decrypt(
        base64.b64decode(url.query[name]), padding.PKCS1v15()
    ).decode()


def _ok(data: Any) -> dict[str, Any]:
    return {"code": "0000", "msg": "ok", "data": data}


def _mock_ecovacs(
    aioclient_mock: AiohttpClientMocker, private_key: rsa.RSAPrivateKey
) -> None:
    """Answer the requests the app's login2 flow makes, for country IN."""
    public_key = base64.b64encode(
        private_key.public_key().public_bytes(
            serialization.Encoding.DER,
            serialization.PublicFormat.SubjectPublicKeyInfo,
        )
    ).decode()
    user = {"uid": "account-user", "accessToken": "account-token"}
    base = r"^https://gl-in-api\.ecovacs\.com/v{}/private/in/EN/" + CLOUD_DEVICE_ID
    base += r"/global_e/3\.16\.1/google_play/1/"
    aioclient_mock.get(
        re.compile(base.format(1) + r"common/getConfig"),
        json=_ok(
            [
                {
                    "key": "PUBLIC.KEY.CONFIG",
                    "value": orjson.dumps({"publicKey": public_key}).decode(),
                }
            ]
        ),
    )
    aioclient_mock.get(
        re.compile(base.format(2) + r"user/login2"),
        json=_ok(
            {
                "uid": None,
                "accessToken": None,
                "loginResult": "HIGH_RISK",
                "riskTicket": "risk-ticket",
                "loginRiskScene": "NEW_DEVICE",
            }
        ),
    )
    aioclient_mock.get(
        re.compile(base.format(1) + r"user/sendEmailVerifyCode"),
        json=_ok({"verifyId": "verify-id"}),
    )
    aioclient_mock.get(
        re.compile(base.format(2) + r"user/loginByRiskVerify"),
        json=_ok({**user, "loginResult": "SUCCESS", "riskTicket": None}),
    )
    aioclient_mock.get(
        re.compile(r"^https://gl-in-openapi\.ecovacs\.com/v1/global/auth/getAuthCode"),
        json=_ok({"authCode": "auth-code"}),
    )
    aioclient_mock.post(
        re.compile(r"^https://portal-as\.ecouser\.net/api/users/user\.do"),
        json={
            "result": "ok",
            "userId": "portal-user",
            "token": "portal-token",
            "last": 604800000,
        },
    )


def _calls(aioclient_mock: AiohttpClientMocker, endpoint: str) -> list[URL]:
    return [
        URL(str(url))
        for _, url, _, _ in aioclient_mock.mock_calls
        if URL(str(url)).path.endswith("/" + endpoint)
    ]


@pytest.mark.usefixtures("mock_device_id")
async def test_login2_risk_check_end_to_end(
    hass: HomeAssistant,
    aioclient_mock: AiohttpClientMocker,
    private_key: rsa.RSAPrivateKey,
    caplog: pytest.LogCaptureFixture,
) -> None:
    """A login Ecovacs flags as a new device completes with the emailed code."""
    _mock_ecovacs(aioclient_mock, private_key)

    with (
        patch(
            "homeassistant.components.ecovacs.config_flow.MqttClient", autospec=True
        ) as mqtt,
        patch(
            "homeassistant.components.ecovacs.async_setup_entry", return_value=True
        ) as setup_entry,
    ):
        mqtt.return_value.verify_config = AsyncMock()
        result = await hass.config_entries.flow.async_init(
            DOMAIN, context={"source": SOURCE_USER}
        )
        result = await hass.config_entries.flow.async_configure(
            result["flow_id"], user_input={}
        )
        assert result["step_id"] == "auth"
        result = await hass.config_entries.flow.async_configure(
            result["flow_id"],
            user_input={
                CONF_USERNAME: _EMAIL,
                CONF_PASSWORD: _PASSWORD,
                CONF_COUNTRY: "IN",
            },
        )

        # login2 said HIGH_RISK, so the flow asked Ecovacs to email a code
        assert result["type"] is FlowResultType.FORM
        assert result["step_id"] == "device_verification"
        assert not result.get("errors")

        result = await hass.config_entries.flow.async_configure(
            result["flow_id"], user_input={CONF_VERIFICATION_CODE: " 123456 "}
        )
        await hass.async_block_till_done()

    assert result["type"] is FlowResultType.CREATE_ENTRY
    assert result["data"][CONF_ACCOUNT_CREDENTIALS] == {
        "access_token": "account-token",
        "user_id": "account-user",
    }
    mqtt.return_value.verify_config.assert_awaited_once()
    setup_entry.assert_called_once()

    # The app's flow, not the one that fails with 1013 / 0003
    (login2,) = _calls(aioclient_mock, "login2")
    assert _decrypt(private_key, login2, "encryptAccount") == _EMAIL
    assert _decrypt(private_key, login2, "encryptPwd") == _PASSWORD
    (send,) = _calls(aioclient_mock, "sendEmailVerifyCode")
    assert send.query["verifyType"] == "EMAIL_LOGIN_RISK_CHECK"
    assert _decrypt(private_key, send, "encryptEmail") == _EMAIL
    (verify,) = _calls(aioclient_mock, "loginByRiskVerify")
    assert verify.query["riskTicket"] == "risk-ticket"
    assert verify.query["verifyId"] == "verify-id"
    assert verify.query["verifyCode"] == "123456"
    assert not _calls(aioclient_mock, "login")
    assert not _calls(aioclient_mock, "verifyDevice")

    # Neither the password nor the risk ticket reaches the log
    assert _PASSWORD not in caplog.text
    assert "risk-ticket" not in caplog.text
