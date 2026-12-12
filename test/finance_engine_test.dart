import 'package:flutter_test/flutter_test.dart';
import 'package:scifin_calc/core/finance/finance_engine.dart';

/// Deterministic vectors G1–G10 from FIN_GLOBAL_SPEC.md §5, plus the
/// loan reference of §3.4 and edge cases.
void main() {
  group('G1 DCA / SIP', () {
    test('500/mo @12% 10yrs beginning-of-period', () {
      final r = DcaSipEngine.calculate(
        const DcaSipInput(
          periodicInvestment: 500,
          annualReturnRate: 12,
          tenureYears: 10,
        ),
      );
      expect(r.totalInvested, closeTo(60000, 0.01));
      expect(r.maturityValue, closeTo(116169.54, 0.05));
      expect(r.schedule.length, 10);
    });
    test('10% step-up variant invested total', () {
      final r = DcaSipEngine.calculate(
        const DcaSipInput(
          periodicInvestment: 500,
          annualReturnRate: 12,
          tenureYears: 10,
          stepUpMode: DcaStepUpMode.percentage,
          stepUpValue: 10,
        ),
      );
      expect(r.totalInvested, closeTo(95624.55, 0.05));
    });
    test('end timing, fixed step-up, inflation, validation', () {
      final end = DcaSipEngine.calculate(
        const DcaSipInput(
          periodicInvestment: 500,
          annualReturnRate: 12,
          tenureYears: 10,
          timing: DcaTiming.endOfPeriod,
        ),
      );
      expect(end.maturityValue, lessThan(116169.54));
      final fixed = DcaSipEngine.calculate(
        const DcaSipInput(
          periodicInvestment: 1000,
          annualReturnRate: 0,
          tenureYears: 2,
          stepUpMode: DcaStepUpMode.fixedAmount,
          stepUpValue: 500,
        ),
      );
      expect(fixed.totalInvested, closeTo(30000, 0.01));
      final infl = DcaSipEngine.calculate(
        const DcaSipInput(
          periodicInvestment: 500,
          annualReturnRate: 12,
          tenureYears: 10,
          adjustForInflation: true,
          inflationRate: 3,
        ),
      );
      expect(infl.realValue, lessThan(infl.maturityValue));
      expect(
        () => DcaSipEngine.calculate(
          const DcaSipInput(periodicInvestment: 0, tenureYears: 10),
        ),
        throwsArgumentError,
      );
    });
  });

  group('G2 multi-currency formatting', () {
    test('USD international default with M shorthand', () {
      expect(formatCurrency(1234567.89, kUsd), r'$1,234,567.89');
      expect(currencyShorthand(1234567.89, kUsd), r'$1.23M');
      expect(formatCurrency(-42.5, kUsd), r'-$42.50');
    });
    test('JPY zero-decimal preset rounds to whole yen', () {
      expect(formatCurrency(1234567.89, kJpy), '¥1,234,568');
    });
    test('INR both grouping modes', () {
      expect(
        formatCurrency(12543210.5, kInr, grouping: GroupingMode.southAsian),
        '₹1,25,43,210.50',
      );
      expect(formatCurrency(12543210.5, kInr), '₹12,543,210.50');
    });
    test('presets, shorthand bands, amount parsing', () {
      expect(kCurrencyPresets.map((p) => p.code), [
        'USD',
        'EUR',
        'GBP',
        'JPY',
        'INR',
        'AUD',
        'CAD',
        'CHF',
      ]);
      expect(currencyByCode('eur'), kEur);
      expect(currencyByCode('XXX'), kUsd);
      expect(currencyShorthand(1500, kUsd), r'$1.50K');
      expect(currencyShorthand(2.5e9, kUsd), r'$2.50B');
      expect(currencyShorthand(999, kUsd), '');
      expect(parseAmount(r'$1,234.56'), 1234.56);
      expect(parseAmount('CHF 1,000'), 1000);
    });
  });

  group('G3 drawdown depletion', () {
    test('250k corpus, 2,500/mo @8% depletes Month 166', () {
      final r = DrawdownEngine.calculate(
        const DrawdownInput(
          initialCorpus: 250000,
          monthlyWithdrawal: 2500,
          annualReturnRate: 8,
          tenureYears: 30,
        ),
      );
      expect(r.depletedAtMonth, 166);
      expect(r.depletionStatus, 'Depleted in Year 14, Month 10');
      expect(r.totalWithdrawn, closeTo(413353.22, 0.05));
      expect(r.finalCorpus, closeTo(0, 0.01));
    });
    test('sustained corpus; hike accelerates depletion', () {
      final sustained = DrawdownEngine.calculate(
        const DrawdownInput(
          initialCorpus: 250000,
          monthlyWithdrawal: 1000,
          annualReturnRate: 8,
          tenureYears: 30,
        ),
      );
      expect(sustained.isDepleted, isFalse);
      final hiked = DrawdownEngine.calculate(
        const DrawdownInput(
          initialCorpus: 250000,
          monthlyWithdrawal: 2500,
          annualReturnRate: 8,
          tenureYears: 30,
          annualHikePct: 5,
        ),
      );
      expect(hiked.depletedAtMonth, lessThan(166));
    });
  });

  group('G4 XIRR and G5 periodic IRR', () {
    final flows4 = [
      for (var m = 1; m <= 12; m++) CashFlow(DateTime(2025, m, 1), -10000),
      CashFlow(DateTime(2026, 1, 1), 128000),
    ];
    test('G4: monthly DCA flows give 12.4817%', () {
      final rate = XirrEngine.xirr(flows4);
      expect(rate * 100, closeTo(12.4817, 0.001));
      expect(XirrEngine.xnpv(rate, flows4).abs(), lessThan(0.01));
    });
    test('G5: periodic IRR of [-10000, 3000, 4000, 5000, 6000]', () {
      expect(
        XirrEngine.irr(const [-10000.0, 3000, 4000, 5000, 6000]) * 100,
        closeTo(24.8883, 0.001),
      );
    });
    test('XIRR validation and clipboard formats', () {
      expect(
        () => XirrEngine.xirr([CashFlow(DateTime(2025), -100)]),
        throwsArgumentError,
      );
      expect(
        () => XirrEngine.xirr([
          CashFlow(DateTime(2025, 1, 1), 100),
          CashFlow(DateTime(2025, 6, 1), 200),
        ]),
        throwsArgumentError,
      );
      expect(() => XirrEngine.irr(const [100.0, 200.0]), throwsArgumentError);
      final parsed = XirrEngine.parseClipboard(
        'Date\tAmount\n'
        '2025-01-01\t-10,000\n'
        '15/01/2025\t50,000\n'
        '05-Mar-2025\t+2,500\n',
      );
      expect(parsed.length, 3);
      expect(parsed[1].date, DateTime(2025, 1, 15));
      expect(parsed[2].amount, 2500);
    });
    test('loss-making IRR is negative', () {
      expect(XirrEngine.irr(const [-10000.0, 9000]), closeTo(-0.10, 1e-9));
    });
  });

  group('G6 TVM solver', () {
    test('mortgage PMT: PV 250k, 6.5%, N=360, FV=0', () {
      final r = TvmEngine.solve(
        const TvmInput(pv: 250000, iy: 6.5, n: 360, fv: 0),
      );
      expect(r.solvedVariable, 'PMT');
      expect(r.pmt, closeTo(-1580.17, 0.01));
    });
    test('solves FV, I/Y, N and BEGIN mode in turn', () {
      final fv = TvmEngine.solve(
        const TvmInput(pv: 1000, iy: 12, n: 12, pmt: 0),
      );
      expect(fv.fv, closeTo(-1126.83, 0.01));
      final iy = TvmEngine.solve(
        const TvmInput(pv: 1000, n: 12, pmt: 0, fv: -1126.8250301319697),
      );
      expect(iy.iy, closeTo(12.0, 0.001));
      final n = TvmEngine.solve(
        const TvmInput(pv: 1000, iy: 12, pmt: 0, fv: -2000),
      );
      expect(n.n, closeTo(69.6607, 0.01));
      final begin = TvmEngine.solve(
        const TvmInput(
          pv: 0,
          iy: 12,
          n: 12,
          fv: -1280.93280433289,
          begin: true,
        ),
      );
      expect(begin.pmt, closeTo(100, 0.01));
    });
    test('exactly one blank required; zero rate degenerates cleanly', () {
      expect(
        () => TvmEngine.solve(
          const TvmInput(pv: 1000, iy: 5, n: 10, pmt: -100, fv: 0),
        ),
        throwsArgumentError,
      );
      expect(
        () => TvmEngine.solve(const TvmInput(pv: 1000, iy: 5)),
        throwsArgumentError,
      );
      final zero = TvmEngine.solve(
        const TvmInput(pv: 1200, iy: 0, n: 12, fv: 0),
      );
      expect(zero.pmt, closeTo(-100, 1e-9));
    });
  });

  group('G7 compound savings', () {
    test('lump 10k + 200/mo @7% monthly-compounded 10yrs', () {
      final r = CompoundSavingsEngine.calculate(
        const CompoundSavingsInput(
          lumpSum: 10000,
          monthlyDeposit: 200,
          annualRatePct: 7,
          years: 10,
        ),
      );
      expect(r.futureValue, closeTo(54713.58, 0.05));
      expect(r.apyPct, closeTo(7.2290, 0.0005));
    });
    test('continuous compounding beats annual at same nominal rate', () {
      final cont = CompoundSavingsEngine.calculate(
        const CompoundSavingsInput(
          lumpSum: 10000,
          monthlyDeposit: 200,
          annualRatePct: 7,
          years: 10,
          frequency: CompoundingFrequency.continuous,
        ),
      );
      final annual = CompoundSavingsEngine.calculate(
        const CompoundSavingsInput(
          lumpSum: 10000,
          monthlyDeposit: 200,
          annualRatePct: 7,
          years: 10,
          frequency: CompoundingFrequency.annual,
        ),
      );
      expect(cont.futureValue, greaterThan(annual.futureValue));
      expect(
        () => CompoundSavingsEngine.calculate(
          const CompoundSavingsInput(
            lumpSum: 0,
            monthlyDeposit: 0,
            annualRatePct: 7,
            years: 10,
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('G8 NPV and payback', () {
    test('outlay 100k, CF [30k,40k,50k,20k] at 10%', () {
      final r = NpvEngine.analyze(
        initialOutlay: 100000,
        annualCashFlows: const [30000, 40000, 50000, 20000],
        discountRatePct: 10,
      );
      expect(r.npv, closeTo(11556.59, 0.05));
      expect(r.profitabilityIndex, closeTo(1.1156, 0.0005));
      expect(r.paybackYears, closeTo(2.6, 1e-9));
      expect(r.discountedPaybackYears, closeTo(3.1540, 0.001));
    });
    test('payback null when flows never recover the outlay', () {
      final r = NpvEngine.analyze(
        initialOutlay: 100000,
        annualCashFlows: const [10000, 10000],
        discountRatePct: 10,
      );
      expect(r.paybackYears, isNull);
      expect(r.discountedPaybackYears, isNull);
      expect(r.npv, lessThan(0));
      expect(
        () => NpvEngine.analyze(
          initialOutlay: 0,
          annualCashFlows: const [1],
          discountRatePct: 10,
        ),
        throwsArgumentError,
      );
    });
  });

  group('G9 retirement / FIRE', () {
    test('60k spending at 4% SWR with 25 years of saving', () {
      final r = RetirementEngine.calculate(
        const RetirementInput(
          desiredAnnualSpending: 60000,
          yearsToRetirement: 25,
          currentSavings: 200000,
          annualContribution: 12000,
          swrPct: 4,
          expectedReturnPct: 7,
        ),
      );
      expect(r.requiredNestEgg, closeTo(1500000, 0.01));
      expect(r.projectedSavings, closeTo(1844474.98, 0.05));
      expect(r.onTrack, isTrue);
      expect(r.surplus, closeTo(344474.98, 0.05));
    });
    test('inflation raises the nominal nest egg; validation', () {
      final r = RetirementEngine.calculate(
        const RetirementInput(
          desiredAnnualSpending: 60000,
          yearsToRetirement: 25,
          currentSavings: 0,
          annualContribution: 0,
          swrPct: 4,
          expectedReturnPct: 7,
          inflationPct: 3,
        ),
      );
      expect(r.requiredNestEgg, closeTo(3140666.89, 0.05));
      expect(r.onTrack, isFalse);
      expect(
        () => RetirementEngine.calculate(
          const RetirementInput(
            desiredAnnualSpending: 60000,
            yearsToRetirement: 25,
            currentSavings: 0,
            annualContribution: 0,
            swrPct: 0,
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('G10 bond pricing and global tax', () {
    test('bond at 4% YTM prices to 1,081.76 with 4.6221% current yield', () {
      final r = BondEngine.price(
        faceValue: 1000,
        couponRatePct: 5,
        yearsToMaturity: 10,
        ytmPct: 4,
      );
      expect(r.cleanPrice, closeTo(1081.76, 0.01));
      expect(r.currentYieldPct, closeTo(4.6221, 0.0005));
      expect(
        BondEngine.yieldFromPrice(
          price: r.cleanPrice,
          faceValue: 1000,
          couponRatePct: 5,
          yearsToMaturity: 10,
        ),
        closeTo(4.0, 0.0005),
      );
      // Par bond: coupon = yield prices at face.
      expect(
        BondEngine.priceAtYield(
          faceValue: 1000,
          couponRatePct: 5,
          yearsToMaturity: 10,
          ytmPct: 5,
        ),
        closeTo(1000, 0.01),
      );
    });
    test('user brackets: 85,000 taxed 20,500 at 30% marginal', () {
      final r = GlobalTaxEngine.marginalIncomeTax(
        taxableIncome: 85000,
        brackets: const [
          MarginalBracket(10000, 10),
          MarginalBracket(40000, 20),
          MarginalBracket(100000, 30),
          MarginalBracket(double.infinity, 40),
        ],
      );
      expect(r.baseTax, closeTo(20500, 0.01));
      expect(r.marginalRatePct, 30);
      expect(r.effectiveRatePct, closeTo(24.1176, 0.0005));
      expect(
        () => GlobalTaxEngine.marginalIncomeTax(
          taxableIncome: 100,
          brackets: const [MarginalBracket(1000, 10)],
        ),
        throwsArgumentError,
      );
    });
    test('capital gains short vs long term with exemption', () {
      final short = GlobalTaxEngine.capitalGains(
        saleValue: 50000,
        cost: 30000,
        holdingYears: 0.5,
        shortTermRatePct: 20,
        longTermRatePct: 15,
      );
      expect(short.kind, 'short-term');
      expect(short.tax, closeTo(4000, 0.01));
      final long = GlobalTaxEngine.capitalGains(
        saleValue: 50000,
        cost: 30000,
        holdingYears: 2,
        shortTermRatePct: 20,
        longTermRatePct: 15,
        longTermExemption: 5000,
      );
      expect(long.kind, 'long-term');
      expect(long.taxableGain, closeTo(15000, 0.01));
      expect(long.tax, closeTo(2250, 0.01));
    });
  });

  group('loan reference (spec §3.4)', () {
    test('300,000 at 6.5% over 360 payments', () {
      final r = LoanEngine.calculate(
        const LoanInput(
          principal: 300000,
          annualRatePct: 6.5,
          paymentsCount: 360,
        ),
      );
      expect(r.basePayment, closeTo(1896.20, 0.05));
      expect(r.totalInterest, closeTo(382633.47, 0.05));
      expect(r.actualPayments, 360);
      expect(r.schedule.last.closing, closeTo(0, 0.01));
    });
    test('extra payments save interest in both modes', () {
      final base = LoanEngine.calculate(
        const LoanInput(
          principal: 300000,
          annualRatePct: 6.5,
          paymentsCount: 360,
        ),
      );
      final tenure = LoanEngine.calculate(
        const LoanInput(
          principal: 300000,
          annualRatePct: 6.5,
          paymentsCount: 360,
          extraPerPeriod: 200,
        ),
      );
      expect(tenure.totalInterest, lessThan(base.totalInterest));
      expect(tenure.tenureReducedPeriods, greaterThan(0));
      final emi = LoanEngine.calculate(
        const LoanInput(
          principal: 300000,
          annualRatePct: 6.5,
          paymentsCount: 360,
          oneTimeExtra: 50000,
          oneTimePeriod: 12,
          prepaymentMode: LoanPrepaymentMode.reduceEmi,
        ),
      );
      expect(emi.revisedPayment, lessThan(emi.basePayment));
      expect(emi.actualPayments, 360);
    });
    test('zero-rate loan divides principal evenly', () {
      final r = LoanEngine.calculate(
        const LoanInput(principal: 120000, annualRatePct: 0, paymentsCount: 12),
      );
      expect(r.basePayment, closeTo(10000, 1e-9));
      expect(r.totalInterest, closeTo(0, 0.01));
    });
  });
}
