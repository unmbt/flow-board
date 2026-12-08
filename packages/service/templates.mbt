///|
pub fn list_project_templates() -> Array[@contract.ProjectTemplateDto] {
  [
    {
      key: "agile",
      name: "通用敏捷研发",
      description: "适合产品与技术团队的迭代研发看板，含「开发中」在制上限预警",
      default_view: "board",
      columns: [
        "待评估", "待开发", "开发中", "测试验收", "已完成",
      ],
    },
    {
      key: "marketing",
      name: "市场活动筹备",
      description: "覆盖创意、物料制作、渠道投放与复盘归档的营销协作流",
      default_view: "board",
      columns: ["创意池", "物料制作", "渠道投放", "复盘归档"],
    },
    {
      key: "content",
      name: "内容排期",
      description: "适合公众号/视频/播客团队的选题、撰稿、审校与发布排期",
      default_view: "list",
      columns: ["选题灵感", "撰稿中", "审校排版", "已发布"],
    },
    {
      key: "blank",
      name: "空白项目",
      description: "标准四栏起步，自由定制你的工作流程",
      default_view: "board",
      columns: ["待处理", "进行中", "待验收", "已完成"],
    },
  ]
}

///|
pub fn build_template_seeds(
  clock : &@ciallo.Clock,
  template_key : String,
) -> (
  Array[@repo.InitColumnSeed],
  Array[@repo.InitTagSeed],
  Array[@repo.InitTaskSeed],
) {
  let cols : Array[@repo.InitColumnSeed] = []
  let tags : Array[@repo.InitTagSeed] = []
  let tasks : Array[@repo.InitTaskSeed] = []

  match template_key {
    "agile" => {
      let ranks = @domain.rebalance_ranks(5)
      let specs : Array[(String, String, Int32?, Bool)] = [
        ("待评估", "#94A3B8", None, false),
        ("待开发", "#64748B", None, false),
        ("开发中", "#3B82F6", Some(3), false),
        ("测试验收", "#F59E0B", None, false),
        ("已完成", "#10B981", None, true),
      ]
      for i in 0..<specs.length() {
        let s = specs[i]
        cols.push({
          id: @repo.next_ulid(clock),
          name: s.0,
          color: s.1,
          position: ranks[i],
          wip_limit: s.2,
          is_done: s.3,
        })
      }
      tags.push({ id: @repo.next_ulid(clock), name: "Bug", color: "#EF4444", })
      tags.push({
        id: @repo.next_ulid(clock),
        name: "Feature",
        color: "#4F46E5",
      })
      tags.push({
        id: @repo.next_ulid(clock),
        name: "TechDebt",
        color: "#F59E0B",
      })
      let tr = @domain.rebalance_ranks(2)
      tasks.push({
        id: @repo.next_ulid(clock),
        column_id: cols[0].id,
        title: "梳理本周迭代需求优先级",
        description_md: "",
        priority: 2,
        position: tr[0],
      })
      tasks.push({
        id: @repo.next_ulid(clock),
        column_id: cols[1].id,
        title: "搭建自动化回归测试用例",
        description_md: "",
        priority: 3,
        position: tr[1],
      })
    }
    "marketing" => {
      let ranks = @domain.rebalance_ranks(4)
      let specs : Array[(String, String, Int32?, Bool)] = [
        ("创意池", "#8B5CF6", None, false),
        ("物料制作", "#3B82F6", Some(4), false),
        ("渠道投放", "#F97316", None, false),
        ("复盘归档", "#10B981", None, true),
      ]
      for i in 0..<specs.length() {
        let s = specs[i]
        cols.push({
          id: @repo.next_ulid(clock),
          name: s.0,
          color: s.1,
          position: ranks[i],
          wip_limit: s.2,
          is_done: s.3,
        })
      }
      tags.push({
        id: @repo.next_ulid(clock),
        name: "线上",
        color: "#3B82F6",
      })
      tags.push({
        id: @repo.next_ulid(clock),
        name: "设计",
        color: "#EC4899",
      })
      let tr = @domain.rebalance_ranks(2)
      tasks.push({
        id: @repo.next_ulid(clock),
        column_id: cols[0].id,
        title: "确定活动核心传播口号与主视觉",
        description_md: "",
        priority: 2,
        position: tr[0],
      })
      tasks.push({
        id: @repo.next_ulid(clock),
        column_id: cols[1].id,
        title: "输出海报与落地页切图",
        description_md: "",
        priority: 3,
        position: tr[1],
      })
    }
    "content" => {
      let ranks = @domain.rebalance_ranks(4)
      let specs : Array[(String, String, Int32?, Bool)] = [
        ("选题灵感", "#94A3B8", None, false),
        ("撰稿中", "#3B82F6", Some(3), false),
        ("审校排版", "#F59E0B", None, false),
        ("已发布", "#10B981", None, true),
      ]
      for i in 0..<specs.length() {
        let s = specs[i]
        cols.push({
          id: @repo.next_ulid(clock),
          name: s.0,
          color: s.1,
          position: ranks[i],
          wip_limit: s.2,
          is_done: s.3,
        })
      }
      tags.push({
        id: @repo.next_ulid(clock),
        name: "长文",
        color: "#6366F1",
      })
      tags.push({
        id: @repo.next_ulid(clock),
        name: "短视频",
        color: "#F97316",
      })
      let tr = @domain.rebalance_ranks(2)
      tasks.push({
        id: @repo.next_ulid(clock),
        column_id: cols[0].id,
        title: "收集本月读者高频问题选题",
        description_md: "",
        priority: 3,
        position: tr[0],
      })
      tasks.push({
        id: @repo.next_ulid(clock),
        column_id: cols[1].id,
        title: "撰写季度产品更新深度长文",
        description_md: "",
        priority: 2,
        position: tr[1],
      })
    }
    _ => {
      let ranks = @domain.rebalance_ranks(4)
      let specs : Array[(String, String, Int32?, Bool)] = [
        ("待处理", "#94A3B8", None, false),
        ("进行中", "#3B82F6", None, false),
        ("待验收", "#F59E0B", None, false),
        ("已完成", "#10B981", None, true),
      ]
      for i in 0..<specs.length() {
        let s = specs[i]
        cols.push({
          id: @repo.next_ulid(clock),
          name: s.0,
          color: s.1,
          position: ranks[i],
          wip_limit: s.2,
          is_done: s.3,
        })
      }
    }
  }
  (cols, tags, tasks)
}
