"""Modular LSTM time-series forecasting engine.

Uses **PyTorch `nn.LSTM`** automatically when `torch` is installed, and falls
back cleanly to a genuine **pure-NumPy LSTM** (forget/input/candidate/output
gates, BPTT with gradient clipping, and Adam optimizer) so forecasting works
100% out of the box with zero extra dependencies.
"""

from __future__ import annotations

import math
from typing import Any

import numpy as np
import pandas as pd


def detect_engine() -> str:
    try:
        import torch  # noqa: F401

        return "pytorch_lstm"
    except Exception:
        return "numpy_lstm"


def _sigmoid(x: np.ndarray) -> np.ndarray:
    x_clip = np.clip(x, -30.0, 30.0)
    return 1.0 / (1.0 + np.exp(-x_clip))


def _create_sequences(
    series: np.ndarray, lookback: int
) -> tuple[np.ndarray, np.ndarray]:
    xs, ys = [], []
    for i in range(len(series) - lookback):
        xs.append(series[i : i + lookback])
        ys.append(series[i + lookback])
    return np.asarray(xs, dtype=np.float64), np.asarray(ys, dtype=np.float64)


class _NumpyLSTM:
    """Compact single-layer univariate LSTM trained via BPTT + Adam."""

    def __init__(self, hidden_size: int = 16, seed: int = 42):
        rng = np.random.default_rng(seed)
        h = max(4, min(64, int(hidden_size)))
        self.h = h
        concat = 1 + h
        scale = 1.0 / math.sqrt(concat)

        # Gate weights: [input_x, prev_h] -> hidden
        self.W = rng.normal(0.0, scale, size=(4 * h, concat))
        self.b = np.zeros(4 * h, dtype=np.float64)
        # Forget-gate bias = 1.0 helps retain long-term temporal context
        self.b[:h] = 1.0

        # Output linear projection: hidden -> scalar prediction
        self.Wy = rng.normal(0.0, 1.0 / math.sqrt(h), size=(1, h))
        self.by = np.zeros(1, dtype=np.float64)

        # Adam state
        self._t = 0
        self._m: dict[str, np.ndarray] = {}
        self._v: dict[str, np.ndarray] = {}
        for k, arr in (("W", self.W), ("b", self.b), ("Wy", self.Wy), ("by", self.by)):
            self._m[k] = np.zeros_like(arr)
            self._v[k] = np.zeros_like(arr)

    def _forward_seq(self, seq: np.ndarray) -> tuple[float, list[dict[str, np.ndarray]]]:
        h = np.zeros(self.h, dtype=np.float64)
        c = np.zeros(self.h, dtype=np.float64)
        cache: list[dict[str, np.ndarray]] = []
        hh = self.h

        for t in range(len(seq)):
            x = np.array([seq[t]], dtype=np.float64)
            z = np.concatenate([x, h])
            gates = self.W @ z + self.b
            f = _sigmoid(gates[0:hh])
            i = _sigmoid(gates[hh : 2 * hh])
            g = np.tanh(gates[2 * hh : 3 * hh])
            o = _sigmoid(gates[3 * hh : 4 * hh])
            c_next = f * c + i * g
            tanh_c = np.tanh(c_next)
            h_next = o * tanh_c
            cache.append(
                {
                    "z": z,
                    "f": f,
                    "i": i,
                    "g": g,
                    "o": o,
                    "c_prev": c,
                    "c": c_next,
                    "tanh_c": tanh_c,
                }
            )
            c, h = c_next, h_next

        y_hat = float((self.Wy @ h + self.by)[0])
        return y_hat, cache

    def predict_one(self, seq: np.ndarray) -> float:
        y_hat, _ = self._forward_seq(seq)
        return y_hat

    def _adam_step(self, grads: dict[str, np.ndarray], lr: float) -> None:
        self._t += 1
        b1, b2, eps = 0.9, 0.999, 1e-8
        params = {"W": self.W, "b": self.b, "Wy": self.Wy, "by": self.by}
        for k, p in params.items():
            g = np.clip(grads[k], -5.0, 5.0)
            self._m[k] = b1 * self._m[k] + (1.0 - b1) * g
            self._v[k] = b2 * self._v[k] + (1.0 - b2) * (g * g)
            m_hat = self._m[k] / (1.0 - b1**self._t)
            v_hat = self._v[k] / (1.0 - b2**self._t)
            p -= lr * m_hat / (np.sqrt(v_hat) + eps)

    def export_weights(self) -> dict[str, Any]:
        return {
            "hidden_size": self.h,
            "W": self.W.tolist(),
            "b": self.b.tolist(),
            "Wy": self.Wy.tolist(),
            "by": self.by.tolist(),
        }

    @classmethod
    def from_weights(cls, weights: dict[str, Any]) -> "_NumpyLSTM":
        inst = cls(hidden_size=int(weights["hidden_size"]))
        inst.W = np.asarray(weights["W"], dtype=np.float64)
        inst.b = np.asarray(weights["b"], dtype=np.float64)
        inst.Wy = np.asarray(weights["Wy"], dtype=np.float64)
        inst.by = np.asarray(weights["by"], dtype=np.float64)
        return inst

    def fit(
        self,
        X_train: np.ndarray,
        y_train: np.ndarray,
        X_val: np.ndarray,
        y_val: np.ndarray,
        epochs: int = 35,
        lr: float = 0.01,
        patience: int = 12,
        lr_decay: float = 0.99,
    ) -> tuple[list[dict[str, float]], int]:
        hh = self.h
        loss_curve: list[dict[str, float]] = []
        n_train = len(X_train)

        best_val = float("inf")
        best_epoch = 0
        best_weights: dict[str, np.ndarray] | None = None
        stale_epochs = 0
        cur_lr = float(lr)

        for epoch in range(1, epochs + 1):
            dW = np.zeros_like(self.W)
            db = np.zeros_like(self.b)
            dWy = np.zeros_like(self.Wy)
            dby = np.zeros_like(self.by)
            sq_err = 0.0

            for idx in range(n_train):
                y_hat, cache = self._forward_seq(X_train[idx])
                err = y_hat - float(y_train[idx])
                sq_err += err * err

                dy = np.array([2.0 * err / n_train], dtype=np.float64)
                last_h = cache[-1]["o"] * cache[-1]["tanh_c"]
                dWy += np.outer(dy, last_h)
                dby += dy

                dh_next = (self.Wy.T @ dy).reshape(hh)
                dc_next = np.zeros(hh, dtype=np.float64)

                for step in reversed(cache):
                    o = step["o"]
                    tanh_c = step["tanh_c"]
                    f = step["f"]
                    i = step["i"]
                    g = step["g"]

                    do = dh_next * tanh_c
                    dc = dh_next * o * (1.0 - tanh_c * tanh_c) + dc_next
                    df = dc * step["c_prev"]
                    di = dc * g
                    dg = dc * i

                    da_f = df * f * (1.0 - f)
                    da_i = di * i * (1.0 - i)
                    da_g = dg * (1.0 - g * g)
                    da_o = do * o * (1.0 - o)
                    da = np.concatenate([da_f, da_i, da_g, da_o])

                    dW += np.outer(da, step["z"])
                    db += da
                    dz = self.W.T @ da
                    dh_next = dz[1:]
                    dc_next = dc * f

            self._adam_step({"W": dW, "b": db, "Wy": dWy, "by": dby}, lr=cur_lr)
            cur_lr *= float(lr_decay)
            train_loss = sq_err / max(1, n_train)

            if len(X_val) > 0:
                val_preds = np.array([self.predict_one(x) for x in X_val])
                val_loss = float(np.mean((val_preds - y_val) ** 2))
            else:
                val_loss = train_loss

            loss_curve.append(
                {
                    "epoch": epoch,
                    "train_loss": round(float(train_loss), 6),
                    "val_loss": round(float(val_loss), 6),
                }
            )

            # Early stopping: keep best validation weights
            if val_loss < best_val - 1e-7:
                best_val = val_loss
                best_epoch = epoch
                best_weights = {
                    "W": self.W.copy(),
                    "b": self.b.copy(),
                    "Wy": self.Wy.copy(),
                    "by": self.by.copy(),
                }
                stale_epochs = 0
            else:
                stale_epochs += 1
                if patience > 0 and stale_epochs >= patience:
                    break

        if best_weights is not None:
            self.W = best_weights["W"]
            self.b = best_weights["b"]
            self.Wy = best_weights["Wy"]
            self.by = best_weights["by"]

        return loss_curve, best_epoch


def _infer_future_dates(dates: list[str], horizon: int) -> list[str]:
    """Infers future date labels using the median spacing of historical dates."""
    parsed = pd.to_datetime(pd.Series(dates), errors="coerce")
    if parsed.notna().sum() >= 2:
        diffs = parsed.dropna().sort_values().diff().dropna()
        step = diffs.median() if not diffs.empty else pd.Timedelta(days=1)
        if step <= pd.Timedelta(0):
            step = pd.Timedelta(days=1)
        last_dt = parsed.dropna().max()
        return [
            (last_dt + step * (k + 1)).strftime("%Y-%m-%d")
            for k in range(horizon)
        ]
    return [f"T+{k + 1}" for k in range(horizon)]


def train_and_forecast(
    dates: list[str],
    values: list[float],
    *,
    lookback: int = 7,
    horizon: int = 12,
    epochs: int = 35,
    hidden_size: int = 16,
    learning_rate: float = 0.01,
    val_ratio: float = 0.2,
    patience: int = 12,
    use_log_transform: bool = False,
    use_differencing: bool = False,
) -> dict[str, Any]:
    """Trains an LSTM on `(dates, values)` and returns history, forecast,
    loss curve, metrics, and a serializable `artifact` for instant reuse later.
    """
    raw_vals = np.asarray([float(v) for v in values], dtype=np.float64)
    n = len(raw_vals)
    if n < 8:
        raise ValueError(
            f"São necessários pelo menos 8 pontos temporais para treinar o LSTM (recebido: {n})."
        )

    # Optional log1p transform (for skewed/exponential positive series)
    can_log = bool(use_log_transform and np.all(raw_vals >= 0))
    work_vals = np.log1p(raw_vals) if can_log else raw_vals.copy()

    # Optional first differencing (for strong non-stationary trends)
    eff_diff = bool(use_differencing and len(work_vals) >= 10)
    if eff_diff:
        model_series = np.diff(work_vals)
        base_last = float(work_vals[-1])
    else:
        model_series = work_vals
        base_last = 0.0

    m = len(model_series)
    eff_lookback = max(2, min(int(lookback), max(2, m // 3)))
    eff_horizon = max(1, min(120, int(horizon)))
    eff_epochs = max(5, min(200, int(epochs)))
    eff_hidden = max(4, min(64, int(hidden_size)))
    eff_lr = max(1e-4, min(0.2, float(learning_rate)))

    v_min = float(np.min(model_series))
    v_max = float(np.max(model_series))
    span = v_max - v_min if (v_max - v_min) > 1e-12 else 1.0
    norm = (model_series - v_min) / span

    X, y = _create_sequences(norm, eff_lookback)
    val_size = max(1, min(len(X) - 2, int(round(len(X) * float(val_ratio))))) if len(X) >= 5 else 0
    split_idx = len(X) - val_size

    X_train, y_train = X[:split_idx], y[:split_idx]
    X_val, y_val = X[split_idx:], y[split_idx:]

    engine = detect_engine()
    best_epoch = eff_epochs
    weights_artifact: dict[str, Any] | None = None
    if engine == "pytorch_lstm":
        loss_curve, pred_all_norm, future_norm = _run_pytorch_lstm(
            X_train, y_train, X_val, y_val, X, norm, eff_lookback, eff_horizon, eff_epochs, eff_hidden, eff_lr
        )
    else:
        model = _NumpyLSTM(hidden_size=eff_hidden, seed=42)
        loss_curve, best_epoch = model.fit(
            X_train, y_train, X_val, y_val, epochs=eff_epochs, lr=eff_lr, patience=patience
        )
        weights_artifact = model.export_weights()
        pred_all_norm = np.array([model.predict_one(x) for x in X], dtype=np.float64)
        window = norm[-eff_lookback:].copy()
        f_list = []
        for _ in range(eff_horizon):
            nxt = model.predict_one(window)
            f_list.append(nxt)
            window = np.roll(window, -1)
            window[-1] = nxt
        future_norm = np.asarray(f_list, dtype=np.float64)

    def _inv_series(norm_arr: np.ndarray) -> np.ndarray:
        return norm_arr * span + v_min

    pred_model = _inv_series(pred_all_norm)
    future_model = _inv_series(future_norm)

    if eff_diff:
        # Reconstruct levels from predicted deltas
        pred_work = work_vals[eff_lookback : eff_lookback + len(pred_model)] + pred_model
        future_work = base_last + np.cumsum(future_model)
    else:
        pred_work = pred_model
        future_work = future_model

    pred_all = np.expm1(pred_work) if can_log else pred_work
    future_vals = np.expm1(future_work) if can_log else future_work

    offset = 1 if eff_diff else 0
    if val_size > 0:
        actual_eval = raw_vals[offset + eff_lookback + split_idx :]
        pred_eval = pred_all[split_idx:]
    else:
        actual_eval = raw_vals[offset + eff_lookback :]
        pred_eval = pred_all

    residuals = actual_eval - pred_eval
    mae = float(np.mean(np.abs(residuals)))
    rmse = float(np.sqrt(np.mean(residuals**2)))
    non_zero = np.abs(actual_eval) > 1e-9
    mape = (
        float(np.mean(np.abs(residuals[non_zero] / actual_eval[non_zero])) * 100.0)
        if np.any(non_zero)
        else 0.0
    )
    sigma = float(np.std(residuals)) if len(residuals) > 1 else mae

    history_rows: list[dict[str, Any]] = []
    for i in range(n):
        pred_val: float | None = None
        split = "warmup"
        if i >= offset + eff_lookback:
            seq_i = i - (offset + eff_lookback)
            if 0 <= seq_i < len(pred_all):
                pred_val = round(float(pred_all[seq_i]), 4)
                split = "val" if (val_size > 0 and seq_i >= split_idx) else "train"
        history_rows.append(
            {
                "date": dates[i],
                "actual": round(float(raw_vals[i]), 4),
                "predicted": pred_val,
                "split": split,
            }
        )

    future_dates = _infer_future_dates(dates, eff_horizon)
    forecast_rows: list[dict[str, Any]] = []
    for k in range(eff_horizon):
        p = float(future_vals[k])
        band = 1.96 * sigma * math.sqrt(1.0 + 0.15 * k)
        forecast_rows.append(
            {
                "date": future_dates[k],
                "predicted": round(p, 4),
                "lower": round(p - band, 4),
                "upper": round(p + band, 4),
            }
        )

    artifact = {
        "engine": engine,
        "lookback": eff_lookback,
        "v_min": v_min,
        "span": span,
        "sigma": sigma,
        "use_log_transform": can_log,
        "use_differencing": eff_diff,
        "weights": weights_artifact,
    }

    return {
        "engine": engine,
        "history": history_rows,
        "forecast": forecast_rows,
        "loss_curve": loss_curve,
        "artifact": artifact,
        "metrics": {
            "mae": round(mae, 4),
            "rmse": round(rmse, 4),
            "mape": round(mape, 2),
            "train_size": int(len(X_train)),
            "val_size": int(val_size),
            "total_points": int(n),
            "lookback": eff_lookback,
            "horizon": eff_horizon,
            "best_epoch": int(best_epoch),
            "epochs_run": int(len(loss_curve)),
            "log_transform": can_log,
            "differencing": eff_diff,
        },
    }


def predict_with_artifact(
    artifact: dict[str, Any],
    dates: list[str],
    values: list[float],
    *,
    horizon: int = 12,
    metrics: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Runs fast inference using a previously saved LSTM artifact (zero retraining)."""
    weights = artifact.get("weights")
    if not weights:
        raise ValueError("Este modelo salvo não possui pesos NumPy reutilizáveis.")

    raw_vals = np.asarray([float(v) for v in values], dtype=np.float64)
    lookback = int(artifact["lookback"])
    v_min = float(artifact["v_min"])
    span = float(artifact["span"]) or 1.0
    sigma = float(artifact.get("sigma", 0.0))
    use_log = bool(artifact.get("use_log_transform", False))
    use_diff = bool(artifact.get("use_differencing", False))
    eff_horizon = max(1, min(120, int(horizon)))

    work_vals = np.log1p(np.maximum(raw_vals, 0.0)) if use_log else raw_vals.copy()
    model_series = np.diff(work_vals) if use_diff else work_vals
    if len(model_series) < lookback:
        raise ValueError(
            f"São necessários pelo menos {lookback + (1 if use_diff else 0)} pontos para prever."
        )

    norm = (model_series - v_min) / span
    model = _NumpyLSTM.from_weights(weights)
    window = norm[-lookback:].copy()
    f_list = []
    for _ in range(eff_horizon):
        nxt = model.predict_one(window)
        f_list.append(nxt)
        window = np.roll(window, -1)
        window[-1] = nxt

    future_model = np.asarray(f_list, dtype=np.float64) * span + v_min
    future_work = (float(work_vals[-1]) + np.cumsum(future_model)) if use_diff else future_model
    future_vals = np.expm1(future_work) if use_log else future_work

    future_dates = _infer_future_dates(dates, eff_horizon)
    forecast_rows = []
    for k in range(eff_horizon):
        p = float(future_vals[k])
        band = 1.96 * sigma * math.sqrt(1.0 + 0.15 * k)
        forecast_rows.append(
            {
                "date": future_dates[k],
                "predicted": round(p, 4),
                "lower": round(p - band, 4),
                "upper": round(p + band, 4),
            }
        )

    history_rows = [
        {"date": dates[i], "actual": round(float(raw_vals[i]), 4), "predicted": None, "split": "history"}
        for i in range(len(raw_vals))
    ]

    return {
        "engine": artifact.get("engine", "numpy_lstm"),
        "mode": "saved_model_inference",
        "history": history_rows,
        "forecast": forecast_rows,
        "loss_curve": [],
        "metrics": {
            **(metrics or {}),
            "total_points": int(len(raw_vals)),
            "horizon": eff_horizon,
        },
    }


def _run_pytorch_lstm(
    X_train: np.ndarray,
    y_train: np.ndarray,
    X_val: np.ndarray,
    y_val: np.ndarray,
    X_all: np.ndarray,
    norm: np.ndarray,
    lookback: int,
    horizon: int,
    epochs: int,
    hidden_size: int,
    lr: float,
) -> tuple[list[dict[str, float]], np.ndarray, np.ndarray]:
    """Optional PyTorch backend when `torch` is installed in the environment."""
    import torch
    import torch.nn as nn

    torch.manual_seed(42)

    class _TorchLSTM(nn.Module):
        def __init__(self, h: int):
            super().__init__()
            self.lstm = nn.LSTM(input_size=1, hidden_size=h, batch_first=True)
            self.fc = nn.Linear(h, 1)

        def forward(self, x):
            out, _ = self.lstm(x)
            return self.fc(out[:, -1, :]).squeeze(-1)

    model = _TorchLSTM(hidden_size)
    opt = torch.optim.Adam(model.parameters(), lr=lr)
    loss_fn = nn.MSELoss()

    xt = torch.tensor(X_train[:, :, None], dtype=torch.float32)
    yt = torch.tensor(y_train, dtype=torch.float32)
    xv = torch.tensor(X_val[:, :, None], dtype=torch.float32) if len(X_val) else None
    yv = torch.tensor(y_val, dtype=torch.float32) if len(y_val) else None

    loss_curve: list[dict[str, float]] = []
    for epoch in range(1, epochs + 1):
        model.train()
        opt.zero_grad()
        pred = model(xt)
        loss = loss_fn(pred, yt)
        loss.backward()
        opt.step()
        t_loss = float(loss.item())
        if xv is not None and yv is not None:
            model.eval()
            with torch.no_grad():
                v_loss = float(loss_fn(model(xv), yv).item())
        else:
            v_loss = t_loss
        loss_curve.append(
            {
                "epoch": epoch,
                "train_loss": round(t_loss, 6),
                "val_loss": round(v_loss, 6),
            }
        )

    model.eval()
    with torch.no_grad():
        pred_all = model(torch.tensor(X_all[:, :, None], dtype=torch.float32)).numpy()
        window = norm[-lookback:].copy()
        f_list = []
        for _ in range(horizon):
            inp = torch.tensor(window[None, :, None], dtype=torch.float32)
            nxt = float(model(inp).item())
            f_list.append(nxt)
            window = np.roll(window, -1)
            window[-1] = nxt

    return loss_curve, pred_all.astype(np.float64), np.asarray(f_list, dtype=np.float64)

