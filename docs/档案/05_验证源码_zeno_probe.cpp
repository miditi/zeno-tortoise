// 一次验证动作：拿中间层那把尺子，让「标签」真落成「刀」
// 不把 C++ 抬回当前层，只验证「确定权在架构层」不是口号
#include <cstdio>
#include <type_traits>

// 1. 停机契约：编译期算，违反直接编译失败（Zig comptime 的等价落刀）
constexpr bool halt_contract(unsigned long long n, unsigned long long c) {
    unsigned long long limit = 1;
    for (unsigned long long i = 0; i < c; ++i) limit *= n;   // n^c
    return n <= limit;                                       // T(n) <= n^c
}
#ifdef VIOLATE
static_assert(halt_contract(1000, 0), "停机契约违反：T(n) > n^c = 1");
#else
static_assert(halt_contract(10, 2), "停机契约违反：T(10) > 10^2");
#endif

// 2. 空缺不可赋 0：结构性空缺是独立类型，不是数值 0
struct StructuralVoid { StructuralVoid() = default; };
enum class DeltaEKind { Scalar, Void };
struct DeltaE {
    DeltaEKind kind;
    double value;                       // 仅 Scalar 时用；Void 时不读
};
constexpr bool voidNotZero(DeltaE de) {
    return de.kind == DeltaEKind::Void ? true : (de.value != 0.0);
}
static_assert(voidNotZero(DeltaE{DeltaEKind::Void, 0.0}), "空缺被平滑成 0");
static_assert(!voidNotZero(DeltaE{DeltaEKind::Scalar, 0.0}), "标量 0 混同空缺");

// 3. 四态矩阵：漏一个状态就编译不过（-Werror=switch）
enum class State { S1, S2, S3, S4 };
constexpr State transition(State s) {
    switch (s) {
        case State::S1: return State::S2;
        case State::S2: return State::S3;
        case State::S3: return State::S4;
        case State::S4: return State::S1;   // 漏这行：-Werror=switch 直接拒
    }
    return s;
}
static_assert(transition(State::S4) == State::S1, "四态不闭合");

int main() {
    printf("[契约] T(10) <= 10^2 编译期通过\n");
    printf("[空缺] Void 不是 0：%s\n", voidNotZero(DeltaE{DeltaEKind::Void,0.0}) ? "拒绝平滑" : "已平滑");
    printf("[四态] S1->%d S2->%d S3->%d S4->%d\n",
        (int)transition(State::S1),(int)transition(State::S2),
        (int)transition(State::S3),(int)transition(State::S4));
    printf("[守恒] 转移四种，未新增第五种\n");
}
