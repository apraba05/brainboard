#!/usr/bin/env python3
"""Turn normalized Terraform drift into an explanation and an HCL proposal."""

import argparse
import json
from pathlib import Path
from typing import Any, Optional

from langchain_core.language_models.llms import LLM


class LocalDriftLLM(LLM):
    """Small deterministic stand-in so the demo needs no model credentials."""

    @property
    def _llm_type(self) -> str:
        return "local-drift-stand-in"

    def _call(
        self,
        prompt: str,
        stop: Optional[list[str]] = None,
        run_manager: Any = None,
        **kwargs: Any,
    ) -> str:
        payload = json.loads(prompt)
        drift = payload["drift"]
        environment_change = next(
            change
            for resource in drift
            for change in resource["changes"]
            if change["path"] == "tags.Environment"
        )

        live_value = environment_change["before"]
        desired_value = environment_change["after"]
        return json.dumps(
            {
                "summary": (
                    "The S3 bucket's Environment tag was changed outside Terraform "
                    f"from {desired_value!r} to {live_value!r}. Applying the current "
                    "configuration will restore Terraform as the source of truth."
                ),
                "accept_drift": {
                    "from": desired_value,
                    "to": live_value,
                    "reason": (
                        "If the manual value was intentional, this HCL change is the "
                        "reviewable PR that would adopt it as the new desired state."
                    ),
                },
            }
        )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("drift_json", type=Path)
    parser.add_argument("terraform_file", type=Path)
    parser.add_argument("proposal_file", type=Path)
    args = parser.parse_args()

    drift = json.loads(args.drift_json.read_text())
    source = args.terraform_file.read_text()
    response = json.loads(
        LocalDriftLLM().invoke(json.dumps({"drift": drift, "hcl": source}))
    )

    change = response["accept_drift"]
    old_literal = json.dumps(change["from"])
    new_literal = json.dumps(change["to"])
    if old_literal not in source:
        raise ValueError(f"expected {old_literal} in {args.terraform_file}")

    args.proposal_file.write_text(source.replace(old_literal, new_literal, 1))
    print(response["summary"])
    print(response["accept_drift"]["reason"])


if __name__ == "__main__":
    main()
