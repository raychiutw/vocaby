#!/usr/bin/env ruby
# TestFlight workflow 的結構式守門(由 check-beta-workflow.sh、check-production-workflow.sh 呼叫):
#   ruby scripts/check-workflow-structure.rb <workflow 檔> <beta|production>
# 解析 YAML 後逐節點檢查,不靠縮排或欄位順序,所以換縮排、改成 flow 寫法(`with: { ref: x }`)都繞不過去。
#
# 不變式:
#   1. 觸發方式:Beta 只有 push main(paths-ignore 固定 `**/*.md`、`docs/**`,不多不少);正式只有 workflow_dispatch。
#   2. 每個 job 都建 github.sha:checkout 的 with 不得有 ref(block 或 flow 寫法都一樣),run 內不得 git checkout／switch／reset。
#   3. 關鍵步驟不得容錯:run 內任何 `||` 一律禁止(只有 OR_ALLOWED 逐行放行,完整行比對、該行只能有一個 `||`);
#      `set +e` 與 `continue-on-error`(任何值)禁止,只有 TOLERANT_STEPS 的步驟(附理由)例外。
#   4. 機密(secrets.X 或 secrets['X'])只能出現在步驟層 env 的值;其他任何位置(workflow／job 層 env、with、run、if、job 的 secrets)都不行。
#   5. concurrency 有指定的 group 且 cancel-in-progress 是 false;最小權限(contents: read);deploy job 用 testflight environment 且只在 main。
require "yaml"

file, kind = ARGV
abort "用法:#{$0} <workflow 檔> <beta|production>" unless file && %w[beta production].include?(kind)

# 允許的 `||` 行(去頭尾空白後完整比對,理由寫在旁邊)。目前沒有:全部改寫成 if／for。
OR_ALLOWED = [].freeze
# 允許容錯的步驟(名稱完整比對)與理由:artifact 過期或不存在時就重新 archive,取回失敗不能讓整個 build 失敗。
TOLERANT_STEPS = { "取回先前的 archive(重跑時)" => "重跑沿用 archive 是最佳化,取不到就照常重新 archive" }.freeze

errors = []
err = ->(message) { errors << message }

begin
  doc = YAML.safe_load(File.read(file), aliases: false)
rescue StandardError => e
  abort "#{file} 不是合法的 YAML:#{e.message}"
end
abort "#{file} 不是 YAML mapping" unless doc.is_a?(Hash)

# 1. 觸發方式(YAML 1.1 會把 `on` 解成 true)
triggers = doc.key?("on") ? doc["on"] : doc[true]
case kind
when "beta"
  if !triggers.is_a?(Hash) || triggers.keys != ["push"]
    err.call("Beta 只能由 push 觸發(不得有 workflow_dispatch、pull_request、schedule 等):#{triggers.is_a?(Hash) ? triggers.keys : triggers.inspect}")
  else
    push = triggers["push"]
    err.call("push 必須只限 branches: [main] 與 paths-ignore") unless push.is_a?(Hash) && push.keys.sort == %w[branches paths-ignore]
    if push.is_a?(Hash)
      err.call("branches 必須剛好是 [main],現在是 #{push['branches'].inspect}") unless push["branches"] == ["main"]
      unless push["paths-ignore"] == ["**/*.md", "docs/**"]
        err.call("paths-ignore 必須剛好是 ['**/*.md', 'docs/**'](只改文件的合併不出 build),現在是 #{push['paths-ignore'].inspect}")
      end
    end
  end
when "production"
  err.call("正式 build 只能由 workflow_dispatch 手動觸發,現在是 #{triggers.is_a?(Hash) ? triggers.keys : triggers.inspect}") unless triggers.is_a?(Hash) && triggers.keys == ["workflow_dispatch"]
end

# 5. permissions、concurrency
err.call("workflow 層 permissions 必須剛好是 contents: read") unless doc["permissions"] == { "contents" => "read" }
group = kind == "beta" ? "vocaby-testflight-beta" : "vocaby-testflight-production"
concurrency = doc["concurrency"]
err.call("concurrency.group 必須是 #{group}") unless concurrency.is_a?(Hash) && concurrency["group"] == group
err.call("concurrency.cancel-in-progress 必須是 false(不取消進行中的上傳)") unless concurrency.is_a?(Hash) && concurrency["cancel-in-progress"] == false

# 4. secrets 只能在步驟層 env 的值。walk 每個字串節點並記路徑。
SECRETS = /\bsecrets\s*(\.|\[)/
def walk(node, path, &block)
  case node
  when Hash then node.each { |k, v| walk(v, path + [k], &block); block.call(path + [k, :key], k.to_s) }
  when Array then node.each_with_index { |v, i| walk(v, path + [i], &block) }
  when String then block.call(path, node)
  end
end
walk(doc, []) do |path, text|
  next unless text =~ SECRETS || (path.last == :key && text == "secrets")
  step_env_value = path.length == 6 && path[0] == "jobs" && path[2] == "steps" && path[4] == "env" && path.last.is_a?(String)
  err.call("機密只能放在步驟層 env 的值,不得出現在 #{path.map(&:to_s).join('.')}") unless step_env_value
end

# 2、3. 逐步驟檢查
jobs = doc["jobs"]
abort "#{file} 沒有 jobs" unless jobs.is_a?(Hash)
jobs.each do |job_id, job|
  err.call("job #{job_id} 不得有 continue-on-error") if job.is_a?(Hash) && job.key?("continue-on-error")
  next unless job.is_a?(Hash) && job["steps"]
  job["steps"].each_with_index do |step, index|
    name = step["name"] || step["id"] || "#{job_id}[#{index}]"
    where = "job #{job_id} 的步驟「#{name}」"
    if step.key?("continue-on-error") && !TOLERANT_STEPS.key?(step["name"])
      err.call("#{where}不得有 continue-on-error(任何值)")
    end
    if step["uses"].to_s.start_with?("actions/checkout@")
      with = step["with"] || {}
      err.call("#{where}的 checkout 不得指定 ref(每個 job 都要建 github.sha)") if with.is_a?(Hash) && with.key?("ref")
      err.call("#{where}的 checkout 不得指定 repository") if with.is_a?(Hash) && with.key?("repository")
    end
    run = step["run"]
    next unless run.is_a?(String)
    step_env = step["env"].is_a?(Hash) ? step["env"].keys : []
    run.scan(/\bASC_[A-Z_]+\b/).uniq.each do |var|
      next if step_env.include?(var) || var == "ASC_KEY_PATH"
      err.call("#{where}用到 #{var},但它沒有在這一步的 env 宣告(機密只放在用到它的那一步)")
    end
    run.each_line do |line|
      text = line.strip
      next if text.start_with?("#")
      if text.include?("||")
        ok = OR_ALLOWED.include?(text) && text.scan("||").length == 1
        err.call("#{where}的 run 有 `||`(容錯或吞掉失敗):#{text}") unless ok
      end
      err.call("#{where}的 run 有 set +e:#{text}") if text =~ /\bset\s+\+[a-z]*e/
      err.call("#{where}的 run 改動 checkout 的 commit:#{text}") if text =~ /\bgit\s+(-\S+\s+)*(checkout|switch|reset)\b/
    end
  end
end

# 5. deploy job:testflight environment、只在 main
deploy = jobs["deploy"]
if deploy.is_a?(Hash)
  err.call("deploy 必須用 environment: testflight") unless deploy["environment"] == "testflight"
  err.call("deploy 只能在 main 上傳(if 要有 github.ref == 'refs/heads/main')") unless deploy["if"].to_s.include?("github.ref == 'refs/heads/main'")
else
  err.call("缺少 deploy job")
end

errors.each { |m| warn "#{file}:#{m}" }
exit(errors.empty? ? 0 : 1)
