# Variant monthly_budget_usd = 15. AWS Budgets may be denied in the Learner Lab:
# off by default so a denied API does not break a live-session apply. Try once:
#   TF_VAR_alert_email=... terraform apply -var enable_budget=true
# If denied: document it (REPORT §13) and use the lab spend counter + COST_LOG.md.
resource "aws_budgets_budget" "monthly" {
  count = var.enable_budget ? 1 : 0

  name         = "${var.name_prefix}-monthly"
  budget_type  = "COST"
  limit_amount = format("%.1f", var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }

  lifecycle {
    precondition {
      condition     = var.alert_email != ""
      error_message = "enable_budget = true needs alert_email (export TF_VAR_alert_email=...)."
    }
  }
}
