import { describe, expect, it } from "vitest";
import { ethiopianAcademicYear, hasRoster, ROSTER_GRADES, transcriptSchoolName } from "./documents";

describe("school document rules", () => {
  it("Grade 12 receives no roster while Grades 9–11 remain eligible", () => {
    expect(ROSTER_GRADES).toEqual([9, 10, 11]);
    expect([9, 10, 11, 12].map(hasRoster)).toEqual([true, true, true, false]);
  });
  it("only the scholarship name omits Special", () => {
    expect(transcriptSchoolName("Burka Harbu Special Secondary School", true)).toBe("Burka Harbu Secondary School");
    expect(transcriptSchoolName("Burka Harbu Special Secondary School", false)).toBe("Burka Harbu Special Secondary School");
  });
  it("detects the school's current Ethiopian year", () => {
    expect(ethiopianAcademicYear(new Date("2026-12-01T02:14:00Z"))).toBe("2019 E.C.");
  });
  it("advances to 2020 on September 12 in the Gregorian pre-leap year", () => {
    expect(ethiopianAcademicYear(new Date("2027-09-11T12:00:00Z"))).toBe("2019 E.C.");
    expect(ethiopianAcademicYear(new Date("2027-09-12T00:00:00Z"))).toBe("2020 E.C.");
  });
  it("rolls over at Ethiopian midnight on an ordinary New Year", () => {
    expect(ethiopianAcademicYear(new Date("2026-09-10T20:59:59Z"))).toBe("2018 E.C.");
    expect(ethiopianAcademicYear(new Date("2026-09-10T21:00:00Z"))).toBe("2019 E.C.");
  });
});