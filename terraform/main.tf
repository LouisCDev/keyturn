locals {
  parameter     = "/${var.name}/api-key"
  parameter_arn = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/${var.name}/api-key"
  functions = {
    service = { handler = "service.handler", actions = ["ssm:GetParameter"] }
    rotate  = { handler = "rotate.handler", actions = ["ssm:GetParameter", "ssm:PutParameter"] }
  }
}

resource "aws_cloudwatch_log_group" "logs" {
  for_each          = local.functions
  name              = "/aws/lambda/${var.name}-${each.key}"
  retention_in_days = 14
}

resource "aws_iam_role" "lambda" {
  for_each           = local.functions
  name               = "${var.name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy" "lambda" {
  for_each = local.functions
  name     = "key"
  role     = aws_iam_role.lambda[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = each.value.actions, Resource = local.parameter_arn },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.logs[each.key].arn}:*" },
    ]
  })
}

# Terraform never manages the parameter, so the key never reaches the state file
resource "aws_lambda_function" "service" {
  function_name    = "${var.name}-service"
  role             = aws_iam_role.lambda["service"].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = local.functions.service.handler
  filename         = data.archive_file.code.output_path
  source_code_hash = data.archive_file.code.output_base64sha256
  environment {
    variables = { PARAMETER = local.parameter }
  }
  depends_on = [aws_cloudwatch_log_group.logs]
}

resource "aws_lambda_function_url" "service" {
  function_name      = aws_lambda_function.service.function_name
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "url" {
  statement_id           = "url"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.service.function_name
  principal              = "*"
  function_url_auth_type = "NONE"
}

resource "aws_lambda_permission" "invoke" {
  statement_id             = "invoke-via-url"
  action                   = "lambda:InvokeFunction"
  function_name            = aws_lambda_function.service.function_name
  principal                = "*"
  invoked_via_function_url = true
}

resource "aws_lambda_function" "rotate" {
  function_name    = "${var.name}-rotate"
  role             = aws_iam_role.lambda["rotate"].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = local.functions.rotate.handler
  timeout          = 30
  filename         = data.archive_file.code.output_path
  source_code_hash = data.archive_file.code.output_base64sha256
  environment {
    variables = { PARAMETER = local.parameter, SERVICE_URL = aws_lambda_function_url.service.function_url }
  }
  depends_on = [aws_cloudwatch_log_group.logs]
}

locals {
  step = {
    for s in ["stage", "verify", "promote", "abandon"] : s => {
      Type       = "Task"
      Resource   = aws_lambda_function.rotate.arn
      Parameters = { step = s }
      ResultPath = null
    }
  }
}

resource "aws_sfn_state_machine" "rotation" {
  name     = var.name
  role_arn = aws_iam_role.states.arn
  definition = jsonencode({
    StartAt = "Stage"
    States = {
      Stage   = merge(local.step.stage, { Next = "Verify" })
      Verify  = merge(local.step.verify, { Retry = [{ ErrorEquals = ["States.ALL"], IntervalSeconds = 5, MaxAttempts = 3 }], Catch = [{ ErrorEquals = ["States.ALL"], ResultPath = null, Next = "Abandon" }], Next = "Promote" })
      Promote = merge(local.step.promote, { End = true })
      Abandon = merge(local.step.abandon, { Next = "Failed" })
      Failed  = { Type = "Fail", Error = "RotationAbandoned" }
    }
  })
}

resource "aws_iam_role" "states" {
  name = "${var.name}-states"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "states.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy" "states" {
  name = "rotate"
  role = aws_iam_role.states.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "lambda:InvokeFunction", Resource = aws_lambda_function.rotate.arn }]
  })
}

resource "aws_iam_role" "scheduler" {
  name = "${var.name}-scheduler"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "scheduler.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy" "scheduler" {
  name = "start"
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "states:StartExecution", Resource = aws_sfn_state_machine.rotation.arn }]
  })
}

resource "aws_scheduler_schedule" "monthly" {
  name                = "${var.name}-monthly"
  schedule_expression = "cron(0 9 1 * ? *)"
  flexible_time_window { mode = "OFF" }
  target {
    arn      = aws_sfn_state_machine.rotation.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = "{}"
  }
}

locals {
  github_statements = [{ Effect = "Allow", Action = ["lambda:UpdateFunctionCode", "lambda:GetFunctionConfiguration"], Resource = [aws_lambda_function.service.arn, aws_lambda_function.rotate.arn] }]
}

output "service_url" {
  value = aws_lambda_function_url.service.function_url
}

output "state_machine_arn" {
  value = aws_sfn_state_machine.rotation.arn
}
